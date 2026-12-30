-- ============================================================================
-- 日本刀ずぶ焼き（裸焼き）シミュレータ：Supabase ランキング用テーブル & RLS 定義
-- 難易度別（Easy / Pro）・1人1枠（難易度×刀工名ごとに自己ベスト1件のみ保持・更新）対応版
-- ============================================================================
-- 【セットアップ / アップデート手順】
-- 1. Supabase ダッシュボード → 左メニュー「SQL Editor」を開く
-- 2. このファイル全体を貼り付けて「Run」を押す（既存テーブルにもそのまま再実行可能）
--    ※ 既存のレコードはすべて difficulty = 'easy' へ自動移行されます
-- ============================================================================

create extension if not exists pgcrypto;

create table if not exists public.rankings (
  id uuid primary key default gen_random_uuid(),
  player_name text not null
    check (char_length(trim(player_name)) between 1 and 16),
  score smallint not null
    check (score between 0 and 100),
  grade text not null
    check (grade in ('最上作', '上々作', '上作', '中作', '失敗作', '刃切れ (失敗)')),
  mean_temp numeric(5,1) not null
    check (mean_temp between 20 and 1050),
  temp_std numeric(5,1) not null
    check (temp_std between 0 and 400),
  water_temp numeric(4,1) not null
    check (water_temp between 5 and 65),
  carbon numeric(4,2) not null
    check (carbon between 0.50 and 0.99),
  sori_mm numeric(5,1) not null
    check (sori_mm between -30 and 70),
  blade_image text,
  difficulty text not null default 'easy',
  created_at timestamptz not null default now()
);

-- 難易度カラム（既存テーブル向け・既存レコードはすべて Easy ランキングへ自動分類）
alter table public.rankings
  add column if not exists difficulty text not null default 'easy';

alter table public.rankings
  drop constraint if exists rankings_difficulty_check;

alter table public.rankings
  add constraint rankings_difficulty_check check (difficulty in ('easy', 'pro'));

-- 刀身画像カラム（既存テーブル向け・最大約260KBのdata URLのみ許可）
alter table public.rankings
  add column if not exists blade_image text;

alter table public.rankings
  drop constraint if exists rankings_blade_image_check;

alter table public.rankings
  add constraint rankings_blade_image_check check (
    blade_image is null
    or (
      char_length(blade_image) <= 260000
      and blade_image ~ '^data:image/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$'
    )
  );

-- 一覧取得時に重い画像本体を読まないための軽量フラグ列
alter table public.rankings
  add column if not exists has_image boolean
  generated always as (blade_image is not null) stored;

-- 正規化済み刀工名キー（前後空白除去＋英字小文字統一）
alter table public.rankings
  add column if not exists player_key text
  generated always as (lower(trim(player_name))) stored;

-- 既存の重複データがある場合は、難易度×刀工名ごとに自己ベスト1件だけ残して整理
with ranked as (
  select
    id,
    row_number() over (
      partition by difficulty, lower(trim(player_name))
      order by score desc, temp_std asc, created_at desc, id desc
    ) as rn
  from public.rankings
)
delete from public.rankings
where id in (select id from ranked where rn > 1);

-- 旧単一列ユニーク制約＆旧インデックスを削除し、難易度×刀工名単位のインデックスへ更新
drop index if exists public.idx_rankings_unique_player;
create unique index if not exists idx_rankings_unique_player_diff
  on public.rankings (difficulty, player_key);

-- 難易度別 Top 20 取得（スコア降順 → 温度ムラ昇順 → 新着順）用インデックス
drop index if exists public.idx_rankings_top;
create index if not exists idx_rankings_top_diff
  on public.rankings (difficulty, score desc, temp_std asc, created_at desc);

-- Row Level Security（RLS）有効化：直接の改ざん(UPDATE)・削除(DELETE)は拒否
alter table public.rankings enable row level security;

drop policy if exists "rankings_public_read" on public.rankings;
create policy "rankings_public_read"
  on public.rankings
  for select
  to anon, authenticated
  using (true);

drop policy if exists "rankings_public_insert" on public.rankings;
create policy "rankings_public_insert"
  on public.rankings
  for insert
  to anon, authenticated
  with check (
    char_length(trim(player_name)) between 1 and 16
    and score between 0 and 100
    and grade in ('最上作', '上々作', '上作', '中作', '失敗作', '刃切れ (失敗)')
    and water_temp between 5 and 65
    and carbon between 0.50 and 0.99
    and difficulty in ('easy', 'pro')
    and (
      blade_image is null
      or (
        char_length(blade_image) <= 260000
        and blade_image ~ '^data:image/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$'
      )
    )
  );

revoke all on table public.rankings from anon, authenticated;
grant select, insert on table public.rankings to anon, authenticated;

-- 旧 8 引数 / 9 引数 RPC が残っている場合はオーバーロード曖昧さを避けるため削除
drop function if exists public.submit_ranking(text, smallint, text, numeric, numeric, numeric, numeric, numeric);
drop function if exists public.submit_ranking(text, smallint, text, numeric, numeric, numeric, numeric, numeric, text);

-- 自己ベスト更新専用 10 引数 RPC（難易度別・新規登録 / 自己ベスト更新 / 既存ベスト維持を原子処理・刀身画像対応）
-- ※ 既存スコアを下げる上書きは一切できないため、他人の高得点改ざんを防止
create or replace function public.submit_ranking(
  p_player_name text,
  p_score smallint,
  p_grade text,
  p_mean_temp numeric,
  p_temp_std numeric,
  p_water_temp numeric,
  p_carbon numeric,
  p_sori_mm numeric,
  p_blade_image text default null,
  p_difficulty text default 'pro'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := trim(regexp_replace(coalesce(p_player_name, ''), E'[\\r\\n\\t]+', ' ', 'g'));
  v_key text := lower(v_name);
  v_img text := nullif(trim(coalesce(p_blade_image, '')), '');
  v_diff text := lower(trim(coalesce(p_difficulty, 'pro')));
  v_existed boolean := false;
  v_row public.rankings%rowtype;
  v_status text := 'kept_best';
begin
  if v_diff not in ('easy', 'pro') then
    raise exception 'invalid difficulty';
  end if;
  if char_length(v_name) < 1 or char_length(v_name) > 16 then
    raise exception 'player_name must be 1..16 chars';
  end if;
  if p_score < 0 or p_score > 100 then
    raise exception 'score out of range';
  end if;
  if p_grade not in ('最上作', '上々作', '上作', '中作', '失敗作', '刃切れ (失敗)') then
    raise exception 'invalid grade';
  end if;
  if p_mean_temp < 20 or p_mean_temp > 1050 then
    raise exception 'mean_temp out of range';
  end if;
  if p_temp_std < 0 or p_temp_std > 400 then
    raise exception 'temp_std out of range';
  end if;
  if p_water_temp < 5 or p_water_temp > 65 then
    raise exception 'water_temp out of range';
  end if;
  if p_carbon < 0.50 or p_carbon > 0.99 then
    raise exception 'carbon out of range';
  end if;
  if p_sori_mm < -30 or p_sori_mm > 70 then
    raise exception 'sori_mm out of range';
  end if;
  if v_img is not null then
    if char_length(v_img) > 260000 or v_img !~ '^data:image/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$' then
      raise exception 'invalid blade_image';
    end if;
  end if;

  select exists(
    select 1 from public.rankings where difficulty = v_diff and player_key = v_key
  ) into v_existed;

  insert into public.rankings (
    player_name, score, grade, mean_temp, temp_std, water_temp, carbon, sori_mm, blade_image, difficulty
  )
  values (
    v_name, p_score, p_grade, p_mean_temp, p_temp_std, p_water_temp, p_carbon, p_sori_mm, v_img, v_diff
  )
  on conflict (difficulty, player_key)
  do update set
    player_name = excluded.player_name,
    score       = excluded.score,
    grade       = excluded.grade,
    mean_temp   = excluded.mean_temp,
    temp_std    = excluded.temp_std,
    water_temp  = excluded.water_temp,
    carbon      = excluded.carbon,
    sori_mm     = excluded.sori_mm,
    blade_image = coalesce(excluded.blade_image, public.rankings.blade_image),
    created_at  = now()
  where excluded.score > public.rankings.score
     or (excluded.score = public.rankings.score and excluded.temp_std < public.rankings.temp_std)
  returning * into v_row;

  if found then
    v_status := case when v_existed then 'updated' else 'inserted' end;
  else
    v_status := 'kept_best';
    select * into v_row
    from public.rankings
    where difficulty = v_diff and player_key = v_key
    limit 1;
  end if;

  return jsonb_build_object(
    'status', v_status,
    'row', to_jsonb(v_row) - 'blade_image'
  );
end;
$$;

revoke all on function public.submit_ranking(text, smallint, text, numeric, numeric, numeric, numeric, numeric, text, text) from public;
grant execute on function public.submit_ranking(text, smallint, text, numeric, numeric, numeric, numeric, numeric, text, text) to anon, authenticated;

notify pgrst, 'reload schema';
