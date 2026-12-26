-- ============================================================================
-- 日本刀ずぶ焼き（裸焼き）シミュレータ：Supabase ランキング用テーブル & RLS 定義
-- ============================================================================
-- 【セットアップ手順（約3分）】
-- 1. https://supabase.com で無料プロジェクトを作成
-- 2. 左メニュー「SQL Editor」→「New query」にこのファイル全体を貼り付けて Run
-- 3. 左メニュー「Project Settings」→「API」から以下2つをコピー：
--      - Project URL        （例: https://xxxxxxxxxxxx.supabase.co）
--      - anon / publishable key（公開用キー。※ service_role キーは絶対に使わない）
-- 4. index.html 内の `SUPABASE_CONFIG`（url / anonKey）に貼り付けてデプロイ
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

-- Top 20 取得（スコア降順 → 温度ムラ昇順 → 新着順）用インデックス
create index if not exists idx_rankings_top
  on public.rankings (score desc, temp_std asc, created_at desc);

-- Row Level Security（RLS）有効化：閲覧と新規登録のみ許可、改ざん(UPDATE)・削除(DELETE)は拒否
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

-- 念のため anon / authenticated には SELECT と INSERT のみ権限付与
revoke all on table public.rankings from anon, authenticated;
grant select, insert on table public.rankings to anon, authenticated;
