-- ============================================================================
-- 日本刀ずぶ焼き（裸焼き）シミュレータ：Supabase ランキング用テーブル & RLS 定義
-- 1人1枠（刀工名ごとに自己ベスト1件のみ保持・更新）対応版
-- ============================================================================
-- 【セットアップ / アップデート手順】
-- 1. Supabase ダッシュボード → 左メニュー「SQL Editor」を開く
-- 2. このファイル全体を貼り付けて「Run」を押す（既存テーブルにもそのまま再実行可能）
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
  created_at timestamptz not null default now()
);

-- 正規化済み刀工名キー（前後空白除去＋英字小文字統一）
alter table public.rankings
  add column if not exists player_key text
  generated always as (lower(trim(player_name))) stored;

-- 既存の重複データがある場合は、刀工名ごとに自己ベスト1件だけ残して整理
with ranked as (
  select
    id,
    row_number() over (
      partition by lower(trim(player_name))
      order by score desc, temp_std asc, created_at desc, id desc
    ) as rn
  from public.rankings
)
delete from public.rankings
where id in (select id from ranked where rn > 1);

-- 刀工名ごとに1レコードのみ許可する一意インデックス
create unique index if not exists idx_rankings_unique_player
  on public.rankings (player_key);

-- Top 20 取得（スコア降順 → 温度ムラ昇順 → 新着順）用インデックス
create index if not exists idx_rankings_top
  on public.rankings (score desc, temp_std asc, created_at desc);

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
  );

revoke all on table public.rankings from anon, authenticated;
grant select, insert on table public.rankings to anon, authenticated;

-- 自己ベスト更新専用 RPC（新規登録 / 自己ベスト更新 / 既存ベスト維持を安全に原子処理）
-- ※ 既存スコアを下げる上書きは一切できないため、他人の高得点改ざんを防止
create or replace function public.submit_ranking(
  p_player_name text,
  p_score smallint,
  p_grade text,
  p_mean_temp numeric,
  p_temp_std numeric,
  p_water_temp numeric,
  p_carbon numeric,
  p_sori_mm numeric
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := trim(regexp_replace(coalesce(p_player_name, ''), E'[\\r\\n\\t]+', ' ', 'g'));
  v_key text := lower(v_name);
  v_existed boolean := false;
  v_row public.rankings%rowtype;
  v_status text := 'kept_best';
begin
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

  select exists(
    select 1 from public.rankings where player_key = v_key
  ) into v_existed;

  insert into public.rankings (
    player_name, score, grade, mean_temp, temp_std, water_temp, carbon, sori_mm
  )
  values (
    v_name, p_score, p_grade, p_mean_temp, p_temp_std, p_water_temp, p_carbon, p_sori_mm
  )
  on conflict (player_key)
  do update set
    player_name = excluded.player_name,
    score       = excluded.score,
    grade       = excluded.grade,
    mean_temp   = excluded.mean_temp,
    temp_std    = excluded.temp_std,
    water_temp  = excluded.water_temp,
    carbon      = excluded.carbon,
    sori_mm     = excluded.sori_mm,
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
    where player_key = v_key
    limit 1;
  end if;

  return jsonb_build_object(
    'status', v_status,
    'row', to_jsonb(v_row)
  );
end;
$$;

revoke all on function public.submit_ranking(text, smallint, text, numeric, numeric, numeric, numeric, numeric) from public;
grant execute on function public.submit_ranking(text, smallint, text, numeric, numeric, numeric, numeric, numeric) to anon, authenticated;
