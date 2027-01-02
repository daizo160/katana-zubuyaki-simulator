# 日本刀ずぶ焼き（裸焼き）シミュレータ 詳細仕様書（確定版 r5.1 / 真・物理＆冶金エンジン Phases 1–3・茎連続物理連成・鑑賞ライティング＆差し込み/化粧研ぎ・火床ゲーム Pro/Easy・ランキング別管理・棟下入水・サウンド・表面脱炭・スマホ縦横完全対応・8層3D物理）

> 基準コード：[index.html](file:///home/antigravity/katana-zubuyaki-simulator/index.html) / [schema.sql](file:///home/antigravity/katana-zubuyaki-simulator/supabase/schema.sql)（`main` 本番確定仕様）  
> デプロイ構成：GitHub（`daizo160/katana-zubuyaki-simulator`）→ Vercel 自動デプロイ（https://katana-zubuyaki-simulator.vercel.app ）＋ Supabase（難易度別ランキング＆刀身画像 DB）

---

## 1. 全体構成・アーキテクチャ・実行パイプライン

- **ファイル形式**
  - フロントエンドは外部ライブラリ・外部画像・外部 CSS・外部 SDK・外部音声に一切依存しない単一 HTML ファイル（HTML5 + CSS3 + Vanilla JavaScript + Web Audio API）。
  - Supabase 連携も標準 `fetch()` による PostgREST / RPC 直接呼び出しで実装し、ゼロ依存を維持。
  - DB 定義・RLS・RPC は [supabase/schema.sql](file:///home/antigravity/katana-zubuyaki-simulator/supabase/schema.sql) に分離管理（既存テーブルへ再実行可能な冪等 SQL・既存レコードはすべて Easy ランキングへ自動分類）。
- **デュアルモード構成（デフォルト：火床ゲーム **Pro**）**
  - **火床ゲーム（`gameMode = true`・初期起動モード・難易度デフォルト `pro`）**：**Pro**（幅 `28 cm` 狭炉・2 倍高 8 段/84 個炭山・青紫炎・炭山下部差し込み・実物寄り肉厚差・放冷強化・炭火ゆらぎ・加熱中火色見本非表示・`0.80s` 引き抜き空冷・`800〜825℃` 適温窓・`880℃` 過熱粗粒）と **Easy**（従来仕様：幅 `40 cm`・白枠付き火色見本・`793〜838℃` 適温窓・`900℃` 過熱粗粒）の 2 難易度を搭載し、ランキングも完全分離管理（常に通常の刃下入水固定）。
  - **シミュレータ（`gameMode = false`）**：加熱温度・水槽水温・皮鉄炭素量・事前反りに加え、環境パラメータ 3 種（**水温ゆらぎ・対流** `0〜100%` / **炉加熱ムラ** `±0〜30℃` / **入水角度** `-10〜+10°`）を指定し、ゼロブロック 2 段階 Worker パイプラインで真・物理 PDE による刃文・反り・断面硬化深さを検証できる解析モード。専用トグル **`#btnFlipMune`**（`⇅ 刃下入水` / `⇅ 棟下入水`）により、刀身を上下反転して棟を下にして焼入れし、**相州伝風の皆焼（ひたつら）・湯走り・棟焼き**を検証できる。
  - ヘッダー右上のモード切替トグル（`#btnModeGame` / `#btnModeSim`）でいつでも相互切替可能。
- **モジュール構成（8領域 + 共有純粋カーネル）**
  - `SUPABASE_CONFIG`・`Ranking` / `Sound` / 共有ジオメトリ生成（`createBladeGeom`） / `Geometry` / 共有純粋カーネル（`createFastPhysicsKernel`・`createFastOpticsKernel`） / `Physics` / `Optics` / `Renderer` / `UI` に責務を明確分離。
  - 従来のスタンプ型（`lobes/valleys/pockets/tobi/hitaDrive`）重花丁子モデルを全面廃止し、抜山沸騰曲線＋酸化スケール・炭素偏析＋Scheil-Avrami 連続 CCT＋2D 局所水温・対流渦＋時間差入水の真・物理エンジン（Phases 1–3）へ置換。
  - 全 **100 箇所**の DOM ID を HTML と JS で 1:1 完全一致させ、未定義参照ゼロを保証する。
  - メインスレッド用の高精細・速報フォールバックカーネルは遅延初期化とし、Worker 利用時の不要な常駐メモリ消費を削減。
- **デュアル・インライン Web Worker（ゼロブロック2段階パイプライン）**
  - `Blob` + `URL.createObjectURL` により外部 JS なしで 2 本のインライン Web Worker を起動。
  - **速報 Worker（`previewWorker`）**：シミュレータモードのスライダー操作・入水向き切替時に `192 × 32 × 8層` 物理 + `1400 × 160` 光学を実行し、`simOpts`（`waterFluct` / `heatSpread` / `entryTilt`）を引き継いでメインスレッド負荷 0ms で追従。
  - **本計算・ライブ焼入 Worker（`simWorker`）＋ 並列光学 Worker プール（`optWorkers`・2〜4 並列）**：
    - 一括計算時：`simWorker` が `560 × 80 × 8層` 物理（＋拡大時オンデマンド **ネイティブ Retina 1:1 タイル最大 `2560 × 960`**）を実行し、`waterT` を含む物理場を `Transferable ArrayBuffer` でゼロコピー転送する。続いて物理カーネルを持たない軽量な **`optWorkers`（CPU コア数連動 2〜4 並列）** が `2048 × 256` 高精細テクスチャを水平ストライプ分割で並列生成する（各 Worker は担当行のみ鍛え肌キャッシュを保持し、同一シード再描画時のキャッシュ再生成コストゼロ）。
    - **リアルタイム焼入アニメーション時（`liveInit` / `liveStep`）**：`SUBMERGING`（水接触以降）〜 `QUENCHING` の全物理ステップ（バッチ同一の適応刻み `0.036→0.055→0.085→0.16s`）と `560 × 64` ライブ光学テクスチャ生成・沸騰強度 `boilStats` 算出を `simWorker` 側へ完全オフロードし、フレームごとに `rgba`・断面図・診断値だけをゼロコピー転送する（メインスレッドの物理・光学ブロック 0ms、泡・湯気・UI 操作を 60fps 維持）。焼入れ完了（`liveComplete`）と同時に最終 `560 × 80` 物理場を同期し、`1400 × 160` → `2048 × 256` 並列高精細へ自動昇格する（火床ゲームの過熱粗粒・脱炭履歴 `preserveForgeHistory` も完全保持）。
  - Worker 非対応環境向けにメインスレッド適応刻みフォールバック（`computePhysicsStep`＋`560 × 64` `renderAnimSync`）および非同期チャンク（12ms タイムスライス）を保持。
- **初回描画保証・例外隔離・iOS / iPadOS / Android 保護**
  - 起動直後は `stdCanvas`（`1400 × 160`）を同期生成して 1 フレーム目を即座に描画。`animCanvas`（`560 × 64`）・`hiResCanvas`（`2048 × 256`）・`tileCanvas`（`2560 × 960`）はいずれも事前確保の固定サイズ Canvas とし、Safari での動的リサイズによる `IndexSizeError` を構造的に排除。
  - 角丸描画は `traceRoundRect` フォールバック経由で実行し、Safari 15 以前での `ctx.roundRect` 未定義エラーを防止。
  - `overscroll-behavior: none`・`touch-action: manipulation`・iOS セーフエリア変数（`--safe-top / --safe-bottom / --safe-left / --safe-right`）・テキスト入力 `16px` フォント指定により、下ドラッグ時のプルリフレッシュ誤爆や iOS 入力フォーカス自動拡大を抑止。
  - Dirty フラグ駆動メインループ（`isAnimating || inForge || Renderer.isDirty() || Renderer.hasActiveBubbles()`）と独立 `try / catch` 隔離（異常時のみ `#diagBanner` 表示）を維持。

---

## 2. 刀身ジオメトリ・区（まち）・姿勢整姿・座標系仕様

- **基本寸法（実物準拠スケール）**
  - 刃長：`700.0 mm`（70.0 cm）
  - 茎長：`200.0 mm`（20.0 cm、`-200〜0 mm` を専用 `80 × 40` 2D 物理ソルバで刀身区元と直接連成）
  - 火床幅：`FORGE_WIDTH_MM = 400.0 mm`（40.0 cm）
  - 身幅：元幅 `35.0 mm` → 先幅 `24.0 mm`（横手 `x = 654.0 mm` まで `0.86t + 0.14t²` で緩やかにテーパー）
  - 切先長：`46.0 mm`（横手 `x = 654.0 mm` ～ 切先先端 `x = 700.0 mm`、中切先）
  - 鎬筋基準：`SHINOGI_BASE = 0.28`（`y = 0` が棟、`y = 0.28` が鎬筋、`y = 1.0` が刃先）
- **ふくら曲線・厳密平行小鎬・切先3D薄肉化**
  - ふくら曲線：`width(u) = max(0.35, 24.0 * (1 - u^2.05))`（`u ∈ [0, 1]`）。
  - 厳密平行小鎬：`d_koshinogi(u) = max(0, width(u) - 0.72 * 24.0)` を全計算・光学・描画で共通使用し、三ツ頭から切先約 54% 地点の棟へふくらと平行に抜ける小鎬を再現。
  - 肉厚分布：棟 `6.3 mm`・鎬筋 `7.2 mm`・刃先 `1.0 mm`（先細りテーパー `1 - 0.14 * x/700`）に、切先楔状薄肉化係数 `1 - 0.62 * u^1.35`（下限 `0.55 mm`）を乗算。
- **90°直交断面展開・区（まち）段差・栗尻茎**
  - 刀身背ライン（`spineY`）の局所接線に対して厳密 90°直交する法線方向へ身幅を展開し、根元ラインの傾き歪みを解消。
  - 根元（`x = 0`）に実刀準拠の **棟区段差 `2.6 mm`**・**刃区段差 `3.2 mm`** を設け、接線連続の反り延長と栗尻（くりじり）先端および中心線上の目釘穴を描画。刀身外周輪郭の区元側縦線（`closePath()`）を廃し、区元での人工的な白線分断を排除している。
- **全長基準の水平整姿（切先やや高めバランス）＆狭幅画面フィット**
  - 茎尻上端〜切先先端の全長基準で `chordAngle` を算出し、`kissakiLiftMm = 3.5 * clamp(soriMm / 18, 0, 1.25)` を加算して鑑賞バランスへ整姿。
  - 画面幅 `640px` 未満のスマホ縦画面では刀身表示幅を画面幅 **`92%`**（通常 `84%`）へ拡大して視認性を確保し、`orientationchange` / `visualViewport` リサイズにも自動追従する。
- **360分割高密度アフィン転写**
  - 本体 260 分割＋切先 100 分割（計 360 ストリップ）で `imageSmoothingQuality = "high"`・行列式ガード（`det >= 1e-4`）・画面外カリング付きアフィン転写を実行。拡大時（`zoom >= 1.65x`）はネイティブ Retina タイルを優先参照する。

---

## 3. 物理・冶金モデル（真・物理＆冶金エンジン Phases 1–3：全厚8層3D陰解法＋抜山沸騰＋Scheil-Avrami連続CCT＋2D局所水温・対流渦）

- **全厚 8 層（表裏対称 4 層・不等間隔表層細密化）陰解法 Thomas 法＋相依存熱伝導＋変態潜熱**
  - 肉厚方向を片側 4 層（全厚 8 層対称）へ分割：Layer 0 表層皮鉄 `12%` / Layer 1 亜表層皮鉄 `21%` / Layer 2 内皮鉄・心鉄遷移 `30%`（`ny <= 0.54`） / Layer 3 心鉄中心 `37%`（`ny <= 0.78` で心鉄 `0.60%C`）。
  - 相・温度依存の実効熱伝導率 `kMult = 1 + 0.72 * xdAvg + 0.25 * mAvg + 0.12 * tLowK`（γ鉄 `20 W/(m·K)` 基準）および **パーライト変態潜熱（`140 * dXd`）・マルテンサイト変態潜熱（`60 * dM`）のリカレッセンス発熱**を毎ステップ陰解法 Thomas 法へ組み込む。
  - `noseActive` は表面 `T0 <= 400℃` かつ亜表層 `T1 <= 460℃`（最低 `2.6s`、上限 `6.4s`）まで持続し、3 段階適応タイムステップ（`0.036s → 0.055s → 0.085s → 0.16s`）・高温未変態セルの Scheil-Avrami 早期スキップおよび後半 `stepFastCoolPhase` での濡れ率 `wet` スムーズ補間により、高精度・高速計算とフラッシュ急冷の不連続排除を両立する。
- **材料不均一場（`rebuildSeedFields`・1/4 グリッド低周波補間・旧スタンプ配列全面撤廃）**
  - **表面酸化スケール＆レーリー・テイラー沸騰フィンガリング核 `scaleField`**：大局の静かな湾〜高い群れ（`bayFreq`, 約 `60〜125 mm`）・丁子群（`groupFreq`, 約 `20〜42 mm`）・刃先から縦に相関して伸びるレーリー・テイラー不安定核（`fingerFreq`, 波長約 `8.3〜14.7 mm` の 2 層連続ノイズ）を滑らかな連続場（2 値化なし）で合成し、迷彩パッチ状の横癒着を防ぎつつ実刀のような「林立する丁子指と深い谷（足）」を生む。さらにシード別揺らぎ係数（`seedScaleBias` / `seedContrast` / `seedVaporGain` / `seedTauScale`）を均衡調整し、シード変更（`#btnSeed`）時に大乱れが過度に大人しい小乱れへ潰れるのを防ぎつつ個体差を保持する。
  - **玉鋼折り返し炭素偏析 `carbonSegField`**：鍛え肌 `hadaField` に沿って `±0.15%C` の局所炭素量ムラを分布させ、層別 `Ms` 点および CCT ノーズ時間 `tauNose` を空間変調する。
  - **結晶粒径ムラ `grainNoiseField` / 炉加熱ムラ `heatNoiseField`**：平均 `0`・標準偏差 `1` に正規化した炉熱ムラ（長手温度勾配 `heatTiltAmp` 含む）に `heatSpread`（`±0〜30℃`）を乗算して入水初期温度へ反映。
- **抜山沸騰曲線・双安定濡れ前線 `w`・蒸気インヒビタ `v`・連続鎬ブランケット・2D局所水温 `Tw`・対流渦**
  - 各セルで局所ライデンフロスト再濡れ温度 `T_MFB = 436.0 + 2.45 * dTsub + 380.0 * (locScale - 0.48) - 290.0 * v + 270.0 * geomEdge + wakeBoost + ridgeBoost - blanketDrop` を算出（静的項は `prepareStepConstants` で `staticMfbArr` へ事前計算）。
  - **鎬筋を跨ぐ連続上昇蒸気ブランケット**：平地側（`K_HEIGHT = 82.0 * hN^2.5`）と鎬地側（`shAbove: 0 → 0.65` で `82.0 → MUNE_BLANKET = 270.0` へ滑らか遷移、`munePen` も連続減衰）を段差なく接続し、強いフィンガリング峰のみに鎬稜線の局所蒸気剥離（`ridgeBoost <= 32.0`）を作用させることで、冷水・高温・高炭素条件や活性シードでは福岡一文字風の**鎬を越える焼刃（鎬を焼く）**が自然に立ち上がる（温水や標準低温では平地内に収まる）。
  - **双安定濡れ前線 `w(x,y,t)`** は固体表面接触線として蒸気浮力 `vW` から切り離し、強い自己触媒ヒステリシス（`+0.80 * w`）と横抑制・縦伸長拡散（`D_WX = 2.00`, `D_WY = 5.10 mm²/s`）により、平地上部での横連結アーチや孤立皆焼パッチを防ぎつつ**刃先から炎の舌のように立ち上がる丁子指と開いた深い谷（足）**を Patankar 陰的風上拡散求解する。
  - **上昇蒸気流束 `v(x,y,t)`**（`D_VX = 12.5`, `D_VY = 5.80 mm²/s`）は丁子 1〜2 粒幅の側方抑制インヒビタとして機能し、隣り合う丁子指の間に深い谷・足を切り込む。
  - **2D 局所境界層水温 `Tw(x,y,t)`**（`C_WBL = 3200 J/(m²·K)`, `D_TWX = 16.0`, `D_TWY = 7.0`, `TAU_MIX = 1.50 - 1.00 * wFluct`）および **粗い `28×8` グリッド上の 10 個の移動する発散ゼロ対流渦（`eddyU/eddyV`）** により、局所熱プルームと冷水巻き込み（`invTauMixLoc`）がリアルタイムに沸騰境界を揺らす。入水初期水温にも `wFluct` 比例の乱流ゆらぎを付与。
  - **時間差入水ダイナミクス（`entryTimeArr` / `entryWakeArr`）**：`entryTilt`（`-10°〜+10°`、切先先行／元先行）・反りカーブ・`muneDown` に応じた実時刻入水と突入時気泡巻き込みウェイク（`K_WAKE = 88.0`）を適用。
- **LUT 高速化 Scheil-Avrami 連続 CCT ＆ Koistinen-Marburger 変態**
  - 事前計算 LUT（`CCT_RATE_LUT[760]`, `JMAK_LUT[801]`（緩やかな Avrami 指数 `1.55` で霞んだ匂口遷移を形成）, `KM_LUT[451]`）により内ループの `Math.exp()` を完全撤廃し、パーライト／ベイナイト拡散変態の Scheil 加算則と `Ms` 以下のマルテンサイト変態（KM 式）を全 8 層で連続積分。
  - 拡散変態温度帯から **トルースタイト暗帯（`troostite`）** と **映り（`utsuri`）**、濡れ前線勾配・蒸気滞留履歴から **匂口・沸（`frontPulse`）** と **蒸気溜まり（`vaporTrap`）** を物理記録する。
- **8層全層ひずみ積分 Euler-Bernoulli 梁理論による焼反り ＋ 事前反り線形重ね合わせ**
  - 8 層すべての熱収縮ひずみ（`α_th = 1.35×10⁻⁵`）とマルテンサイト変態膨張ひずみを積分し、素延べ事前反り `preSoriMm`（`-10.0〜+30.0 mm`）を `soriMm = clamp(preSoriMm + quenchSoriMm, -28.0, 62.0)` で即時反映する。
- **茎（`-200〜0 mm`）専用 `80 × 40` 2D 物理ソルバ＆区元直接結合（`stepNakagoSub`）**
  - 刀身グリッドのインデックス・採点基準・光学解像度を一切変えず、茎領域に専用 `80 × 40` 2D 物理場（`nkTemp`, `nkWet`, `nkVapor`, `nkMart`, `nkUtsuri`, `nkScheil`, `nkDiffFrac`, `nkAust`, `nkScale`, `nkThick`, `nkInvTau`, `nkStaticMfb`, `nkMsArr`）を併設（全 3,200 セル＝刀身の約 `7%` で高速動作）。
  - 毎サブステップで茎右端（`ix = NK_NX - 1`）⇔ 刀身区元（`ix = 0`）の温度・濡れ前線・蒸気膜・マルテンサイト・映りを直接結合し、人工的な区元減衰（`rootDrop`）を撤廃。
  - シミュレータ加熱時（`resetFields` / `setNakagoHeatingTemp`）は炉端の自然な熱伝導勾配 `exp(-(distMm / 138.0)^1.95)` でハバキ下〜茎上部をオーステナイト化し、火床ゲーム（`stepForgeHeating`）では 2D 熱伝導＋炉輻射加熱を実時間計算。`liveFrame` / `liveComplete` / `fullDone` および火床スナップショットで Worker ⇔ メインスレッド間を完全同期する。
  - これにより加熱温度・水温・シードに応じて、焼刃・棟焼き・映りが区元を跨いでハバキ下（`0〜20 mm`）を貫通し、生ぶ茎上部（`~18〜41 mm`）で自然に焼き落とし・茎焼き込みへ収束する。
- **シミュレータ専用：棟下入水（逆さ焼き・相州伝風 皆焼検証，`muneDown = true`）**
  - `#btnFlipMune` 切替時（かつ `useLocalHeat = false` 時のみ有効）に、入水順序（`yOffMm`）・蒸気浮力移流符号（`buoySign = +1`）・棟滞留抑制解除（`muneBlanketDrop = 0`, `munePen = 1.0`）を統一物理式で反転させ、棟側から平地〜鎬地へ広がる有機的な **皆焼（ひたつら）・湯走り・棟焼き** を再現する。

---

## 4. 40cm 炭火火床ゲーム仕様（部分加熱物理・上下左右操作・900℃不可逆粗粒ペナルティ・採点）

- **40cm 炭火火床 リアルタイム部分加熱 PDE（`stepForgeHeating`）**
  - 炉温度 `T_FURNACE = 980.0 ℃`（安全クランプ上限 `1020.0 ℃`）、基準熱伝達 `H_FORGE = 1040.0 * distPower`、炉前環境放射放冷 `EPS_SIGMA = 1.08e-8`（810℃ で約 `-3.2 ℃/s`）・対流放冷 `H_AIR = 6.8`、CFL 安定な 2D 伝熱拡散（`sKXf = sdt * 1.85`・`sKYf = sdt * 12.5`、厚み方向 8 層 Thomas 法連成）で刀身各部の温度をリアルタイム更新する。
  - **上下距離による連続火力調整（`forgeDistNorm ∈ [0.0, 1.0]`・初期値 `0.35`）**：
    - 火力倍率：`distPower = 0.05 + 1.35 * (1 - d) * (1 + 0.35 * d)`
      - `0.00`（**強火・近**）：`1.40×`・平衡上限 **約 960℃**（素早い予熱。当て続けると 900℃ 超えの危険域へ到達）
      - `0.35`（**中火**・初期位置）：`1.035×`・平衡上限 **約 953℃**（元〜切先を揃えやすい標準距離）
      - `0.70`（**弱火・遠**）：`0.55×`・平衡上限 **約 932℃**（輻射幅が広がり刃〜棟を均一に包む微調整距離）
      - `1.00`（**休め・徐冷**）：`0.05×`・平衡上限 **約 709℃**（約 `-4.5 ℃/s` の穏やかな降温と内部熱拡散で過熱リカバリー・温度ムラ均し）
  - **刃〜棟の縦方向均一加熱バランス**：実効肉厚係数（`2.40 + 0.03 * thickMm`）と強い縦方向熱伝導（`sKYf = sdt * 12.5`）により、適温到達時の刃先〜棟温度差を約 `20℃` 前後に抑制。
  - **加熱中の不可逆最高到達温度履歴（`peakHeatArr` / `peakHeatCol` / `hasCoarsePeak`）**：
    - 加熱中の各セル・各列が達した最高温度を不可逆に記録する。一度でも **900℃ 以上**に達した箇所は、入水前に遠火へ逃がして 810℃ 台まで冷ましても結晶粒の粗大化が戻らず、そのまま光学描画（地沸びっしり）と備前伝ペナルティへ反映される。
  - **表面脱炭（脱炭素）履歴（`decarbArr` / `decarbCol` / `hasDecarb`）**：
    - 火床ゲーム加熱中（`nT0 > 750.0℃`）のみ不可逆に蓄積（`dC = 0.00032 * (exp(2.25 * uT) - 1) * (1 + 0.35 * ny) * dt`、上限 `0.38`、`>= 0.03` で `hasDecarb = true`）。シミュレータモードでは `useLocalHeat = false` により完全無効でベンチマーク値への影響ゼロ。
    - 焼入れ時には Layer 0（`rCrit0 + 260 * locDecarb`、勾配・最高マルテンサイト率低減）および Layer 1（`rCrit1 + 110 * decarbArr`）へ作用し、長時間高温保持による甘焼き化・軟化を再現する。
- **操作インターフェース（スマホタッチ・マウス・キーボード・ホイール）**
  - **2D ドラッグ（タッチ／マウス）**：火床付近（上端 `-34px` 以内の広い掴み判定）を掴むと上下左右ともに指・カーソルへ直接追従。刀身側をタップした場合は左右のみ移動し上下は相対ドラッグとなるため、誤操作で急に強火へ飛び上がることがない。
  - **キーボード**：`←` `→` / `A` `D` で左右移動、`↑` `↓` / `W` `S` で上下距離調整、`Space` / `Enter` で加熱開始・即座に入水、`Escape` で刀身鑑賞モーダル／ランキングモーダル／鑑定書モーダル／モバイル設定ドロワー閉鎖（`INPUT` / `TEXTAREA` フォーカス中・ランキングモーダル・鑑賞モーダル表示中は火床ショートカットを完全抑止）。
  - **マウスホイール**：火床ステージ中は上下の距離調整、完了後の鑑賞ステージではカーソル中心ズーム。
- **完全目隠し火色ルール（温度数値の完全秘匿）＆脱炭の定性警告**
  - 火床ゲームの `IDLE`・`FORGE_HEATING`・`SUBMERGING`・`QUENCHING`・`LIFTING` 中は、上部 HUD の温度表示をすべて **`火色で判断`**（焼き割れリスクは `--- %`）に秘匿し、断面図・温度オーバーレイ・加熱温度スライダーを無効化／非表示とする。
  - 加熱中に脱炭が進行すると、温度数値は伏せたまま `#phaseBadge` に定性警告を表示（中程度 `mean >= 0.042 || max >= 0.075` で注意 `badge busy`、重度 `mean >= 0.085 || max >= 0.14` で警告 `badge err`）。
  - 刀身上部に温度数値なしの **火色見本バー（`#forgeGuide`）** を表示（刀身と同一の `evalBlackbody(T)` で描画し、重花丁子適温帯 `795〜835℃` のみ白枠で提示）。
  - 火床下部のハンドルピルには距離に応じた定性ラベル（`強火・近` / `中火` / `弱火・遠` / `休め・徐冷`）のみを表示し、狭幅端末でも左右画面外へ見切れないようクランプ配置する。
- **焼入れ結果の採点・等級・900℃ 備前伝過熱粗粒ペナルティ・脱炭ペナルティ・答え合わせモーダル（`evaluateForgeResult` / `#evalModal`）**
  - 水揚げ完了（`COMPLETE`）時に **100 点満点** で自動採点：
    1. **温度均一性（35 点）**：適温帯（`793〜838℃`）適合率と長手方向標準偏差 `stdT`、生刃（`< 735℃`）・過熱（`> 842℃`）ペナルティ。
    2. **重花丁子・ムラ（35 点）**：刀身本体 10 区間の焼刃高さ・起伏（`stdH`）・谷の深さ（`minH`）の平均と最弱区間を評価。
    3. **帽子・返り（15 点）**：切先の入水温度と硬化率の適正度。
    4. **健全性（15 点）**：焼き割れリスク回避（`crackRisk >= 64.0%` または入水時 `localPeakHeat >= 935.0℃` で **刃切れ (失敗)** 判定・総合点上限 `46 点`）。
    5. **備前伝 900℃ 以上 過熱粗粒ペナルティ（不可逆減点）**：
       - 本体〜切先の最高到達温度 `peakMaxT >= 900.0℃` で発動し、`coarsePenalty = round(clamp(10 + (peakMaxT - 900) * 0.40 + over900Ratio * 24, 10, 38))`（**`-10〜-38 点`**）を総合点から直接減点。
       - 結晶粒粗大化・地沸びっしりとなり備前伝の格調を損なうため、総合点上限を **`77 点`** に制限（**最上作・上々作は到達不可**）。
    6. **表面脱炭ペナルティ（不可逆減点）**：
       - `decarbPenalty`（`0〜26 点`、`>= 2` で警告表示 `#evalPenaltyBanner`）を総合点から減点し、`decarbPenalty >= 12` で総合点上限を **`84 点`** に制限（**最上作不可**）。`meanDecarb >= 0.02` の場合は `#evalTempSummary` にも `脱炭 -X.XX%C` を併記。
       - 発動時は鑑定書上部に警告バナー `#evalPenaltyBanner` と専用講評（入水前に冷ました場合も戻らない旨・素早い加熱の助言を含む）を表示する。
  - **等級判定（全 6 種）**：`90点以上` **最上作** / `78点以上` **上々作** / `65点以上` **上作** / `50点以上` **中作** / `49点以下` **失敗作** / 過熱割れ時 **刃切れ (失敗)**。
  - **答え合わせ温度プロファイル（`#evalTempCanvas`）**：
    - 適温帯（`795〜835℃`）の緑帯に加え、**`900℃` 以上の赤系危険帯シェーディング＆境界破線**を表示（`peakMaxT > 910℃` で縦軸上限を `975℃` へ自動拡張）。
    - 入水時の温度カーブ（火色実線）に加え、入水前に冷ました場合や 900℃ を超えた場合は**加熱中の最高到達温度履歴カーブ（`peakProfile` 破線）**を重ねて描画。
  - 閉じた後も `📜 鑑定書`（`#btnShowEval`）でいつでも再表示可能。完了後は最大 `20x` 拡大（Retina 1:1 タイル）・8 層断面図・温度／蒸気膜オーバーレイが解放される。
- **難易度モード：Pro（デフォルト）vs Easy**
  | 項目 | **Pro（初期デフォルト）** | **Easy（従来仕様）** |
  | :--- | :--- | :--- |
  | 火床幅・熱分布 | **`28 cm` 立体炭山（2 層サンドイッチ遮蔽）・平坦芯＋緩裾分布**（`flatR=0.38*halfW`, `outerR=1.14+0.14*d`, `cos^0.72`） | `40 cm`・開放火床・平坦トップ分布 |
  | 炭山オクルージョン（火色確認） | **`dNorm < 0.52` は前面炭山で刀身色を完全遮蔽**（`>= 0.76` で引き出し確認・`distPower = 0`・約 `1.7℃/s` 放冷） | なし（加熱中も常時可視） |
  | 実効肉厚差＆茎側抜熱 | 実寸寄せ（`5.35 + 0.16*thick` & `0.12*lenRatio` & `0.30*u^1.15`）、茎側抜熱は火床被覆時ゼロ・火床外 `0.010` | 均一寄り（`2.40 + 0.03*thick`）、茎側抜熱は火床被覆時ゼロ・火床外 `0.010` |
  | 放冷・炉温・熱伝達 | `T_F=980℃` / `H_F=960` / `EPS=0.94e-8` / `H_AIR=5.8`（炭中・強火 815℃ まで約 `13.2s`、中火約 `18.2s`） | `T_F=980℃` / `H_F=1040` / `EPS=1.08e-8` / `H_AIR=6.8`（中火 815℃ まで約 `7.5s`） |
  | 炭火ゆらぎ・ホットスポット | あり（`breath ±18%`・`shift ±32mm`・音響/炎連動） | なし（固定均一） |
  | 火色見本（`#forgeGuide`） | **白枠なし・加熱中は非表示（`.pro-blind`）** | 白枠付きで加熱中も常時表示 |
  | 引き抜き空冷（`SUBMERGING`） | **`0.80 s` 空冷（`5.55×` 抜熱係数・本体 `-13.8℃` / 切先 `-17.3℃` 目安）** | なし（即時スナップショット） |
  | 適温帯 / 温度ムラ許容 | **`800〜825℃`** / `stdT <= 4.0℃` / 切先 `±14℃` | `793〜838℃` / `stdT <= 6.0℃` / 切先 `±24℃` |
  | 過熱粗粒ペナルティ | **`>= 880℃`**（`-12〜-42点`、上限 `75点`） | `>= 900℃`（`-10〜-38点`、上限 `77点`） |
  | 脱炭しきい値 / 警告 | `745℃`超・`0.00013`（`-2〜-28点`、上限 `82点`、目安 `65〜105秒`） | `750℃`超・`0.00032`（`-2〜-26点`、上限 `84点`） |

---

## 5. 光学・研磨レンダリング・軽量火床描画モデル

- **デフォルト表示モード：匂口・沸強調（`visMode = "nioi"`）**
  - 通常時は常に「匂口・沸強調」で描画。ボタン操作により「温度・組織（`temp`）」「蒸気膜・沸騰（`vapor`：2D 局所水温 `waterT` の熱プルーム／完了後は `vaporTrap` 滞留履歴を暖色ブレンド表示）」をトグル切替可能。
- **未焼入れ加熱専用・高速キャッシュパス（`ensureBaseSteelCache` / `renderRows`）**
  - `hasQuenchFields === false`（`IDLE`・`FORGE_HEATING`・`HEATING`）の通常モードでは、シード別に事前構築した地鉄＋鎬地 RGB キャッシュへ表面温度のバイリニア補間＋黒体放射 `evalBlackbody(T)` のみを直接合成。ピクセル出力を 1 ビットも変えず（SHA-256 完全一致）、加熱中フレーム描画を約 **2.3 倍高速化** する。
- **焼入れ後 2048×256 超高精細 ＋ ネイティブ Retina タイル（最大 2560×960）＋ サブミリ足・葉・多層小板目・900℃過熱「地沸びっしり」・脱炭曇り**
  - Catmull-Rom バイキュービック補間＋2オクターブ連続ノイズによるサブミリ有機輪郭変調、2段ドメインワープ等高線による有機的な多層鍛え目（**小板目・杢目・地景**）＋平地拭い目／鎬地磨き筋、8 層硬化深さ `martDepth` 連動の霜銀〜銀灰、mm 連続座標の 2 スケール結晶粒子（`evalCrystalGrain`：マイクロファセット角度連動の瞬き付き）によるブロック化ゼロの **小沸・沸・砂流し・金筋**、匂口 3 層構造（地鉄側締まり暗帯→匂い霞→匂い芯＋刃中青白冴え＋刃縁刃艶）と刀剣図録 S 字トーンカーブ（`TONE_LUT`）、トルースタイト暗帯・映り・鏡面鎬地と棟焼きを物理直結描画。
  - **鑑賞ライティング（`#lightSlider`: `-60°〜+60°`）＆研ぎ仕上げ切替（`#btnPolish`: 差し込み研ぎ / 化粧研ぎ）**：物理再計算なしで全光学 Worker に `optView` を同期。負角側では反り・蛤刃曲面に沿った 3D 鏡面反射帯が刀身と鎬地上を滑り、正角側では地鉄が漆黒へ沈み込んで備前映り（最大 2.3×）・沸・金筋が鋭く浮かび上がる。差し込み研ぎ（古典・黒灰地鉄＆働き鮮明）と化粧研ぎ（現代・ふっくら白い刃取りヴェール＆鮮明な横手）を 1 クリック切替可能。
  - **物理境界連動サブミリ「足（あし）」＆「葉（よう）・打ちのけ」合成（`ensureHatarakiCache` / `shadePixel`）**：`src.mart` から実際の刃文の谷・峰を自動検出し、1mm 空間バケットにより O(1) 参照。**足**は検出された刃文の谷から傾き・深さ連動で刃先へ抜ける匂い足・小足・長足・連れ足・逆足を生成し、**葉・打ちのけ**は高い丁子峰上の打ちのけ・飛び葉および刃中の明葉・暗葉を物理温度連動描画（低温直刃・生刃では自動抑制）。
  - **生ぶ茎（うぶなかご）物理連動プロシージャル描画（`getNakagoTexture` / `updateNakagoHeatOverlay` / `drawRealisticNakago`）**：`768 × 128` テクスチャへ `Physics.nkMart` / `Physics.nkUtsuri` をサブミリ有機ワープ付きで直接サンプリングして描画。**ハバキ下（`0〜18.5 mm`）** は刀身と同一輝度・同一光学（黒灰地鉄・鏡面鎬地・匂口・沸・映り・棟焼き）＋横引き化粧鑢＆斜め切り境界で区元をシームレスに接続し、**生ぶ茎本体（`18.5〜200 mm`）** は白銀鋼の大筋違（勝手下がり）鑢目・鎬筋の下へ物理計算された**焼き落とし・茎焼き込み**を硬質な光沢として自然に浮かび上がらせる。さらに加熱・焼入れ中は `80 × 40` `nkHeatCanvas` による 2D 黒体放射オーバーレイを 28 分割アフィン転写で重ね合わせ、区元の赤熱色段差を完全解消（メイン画面＆ランキング 3 パネル写真共通、面取り目釘穴付き）。
  - **900℃ 以上過熱領域の粗粒光学表現（`shadePixel`）**：`hasCoarsePeak` が立っている場合のみ `peakHeatArr` を参照（通常時は追加コストゼロ）。`896℃` 超（`900℃` で `coarseAmt = 0.28` → `945℃` で `1.0`）の領域では、地鉄（`M < 0.68`）に 2 スケールの高輝度結晶粒子を密散布して **地沸びっしり** を描き、匂口は **荒沸化**、備前伝特有の **映り** は最大 `72%` 減退させる（`2048×256` Worker・拡大 Retina タイルにも完全同期）。
  - **表面脱炭の光学曇り（`shadePixel`）**：`hasDecarb` が立っている場合のみ `decarbArr` を参照（`dc > 0.035`）。`tightCore`・`nieSpark`・`yoLum` を最大 `45%` 減衰させ、マットな灰色の酸化曇りベール（最大 `22%`）を重ねて冴えの欠けた甘焼き肌を表現（Worker・拡大タイルにも完全同期）。
  - **棟下入水（相州伝風 皆焼）光学切替（`opt.muneDown`）**：鎬地側（`ny < sNorm`）にも有機輪郭ワープ・温水ぼかし・沸増強（`1.25×`）・砂流し（`muneSunagashi`）を解放し、平地側では備前伝の丁子足（`effAshi` / `ashiNioi`）を `0.30×` に抑えつつ沸（`1.22×`）と砂流し（`1.45×`）を強める（`opt.muneDown === false` の通常描画は完全非変更）。
- **軽量ゼロ GC 火床描画（`drawForgeBed` / `drawForgeMoundBack` / `drawForgeMoundFront`）**
  - 熾き火の暖色輻射光（`forgeGlowSprite`）・青紫炎オーラ（`forgeFlameGlowSprite`）と青紫〜紫（`青紫〜紫`）の彫刻済み尖り炎スプライト（`flameTongueOuter` / `flameTongueCore`・`64×128`）を事前ベイクし、加算合成（`lighter`）＋高速 3 次高調波乱流＋左右せん断うねり＋分離上昇炎プルームプール（`MAX_FLAME_PUFFS = 72`）＋炭山隙間の加算炎芯（`12` 本）で激しく燃え上がる青紫の炎を 60fps・ゼロ GC で描画。
  - Pro 28cm 炭山は従来比 2 倍高（ビューポート別の高さ上限・短辺横画面自動調整付き、加熱時は炭山下部へ深く差し込み）の `8` 段／`84` 個積み上げ松炭＋稜線 `17` 点で描画し、赤熱した松炭と速度軌跡ストリーク火の粉（`MAX_EMBERS = 240`）はパレット（`COAL_PALETTE` / `EMBER_PALETTE` / `SPARK_CORE_PALETTE` / `CHAR_CRUST_PALETTE`）参照で文字列生成ゼロ（Easy は `24` 個）。Pro 引き出し確認中（`dNorm >= 0.76`）は炎と火の粉を刀身下へ自動抑制し、赤熱色の目利きを妨げない。
- **3 パネル刀身ギャラリー画像生成（`Renderer.captureBladeShowcase`）**
  - ランキング登録用にオフスクリーン `1200 × 440` Canvas へ **①全体像 / ②中央物打ち拡大（`290..470 mm`） / ③切先・帽子拡大（`595..700 mm`）** の 3 パネル美術館風レイアウト（＋刀工銘・得点・等級・条件ラベル）を合成。ライブビューポート状態を変更しない独立ローカル頂点バッファと厳密バウンディングボックス垂直センタリングを採用し、`Optics.isHiResActive()` が真の超高精細テクスチャを優先参照する。
  - エンコードは `image/webp`（品質 `0.82`）優先、未対応／上限超過時は `image/jpeg`（品質 `0.84 → 0.72 → 0.62 → 0.50`）へ段階フォールバックし、**`260,000` 文字以内**の Data URL に確実に収める。

---

## 6. フェーズ遷移・実水没限定 8,100 沸騰泡・自動水揚げ・プロシージャル音響

- **フェーズ遷移**
  - **火床ゲーム**：`IDLE`（炉前待機中）→ `FORGE_HEATING`（開始ごとに毎回ランダムシード `nextRandomSeed` を自動採番し、鍛え肌・酸化スケール・Pro 炭火位相を新規生成・リアルタイム部分加熱）→（入水操作）→ `SUBMERGING` → `QUENCHING` → `LIFTING` → `COMPLETE`（刀身整姿＆`2048×256` 昇格開始・刀身画像キャッシュ生成、完了 **0.5 秒後** に自動採点モーダル表示・ランキング登録受付）。
  - **シミュレータ**：`IDLE`（素延べ待機中・空中高さ `27%`）→ `HEATING`（`1.2s` 昇温赤熱）→ `SUBMERGING`（`0.85s` `easeInOutCubic` で水中深さ `76%` へ沈下、水面位置 `55%`）→ `QUENCHING`（水中急冷・沸騰）→ `LIFTING`（心鉄温度が `max(50.0, waterTemp + 5.0) ℃` 以下で自動水揚げ、`1.4s` で水平整姿）→ `COMPLETE`（自然空冷・`2048×256` 昇格）。**棟下入水時**は刀身・茎・横手・断面図インセットを上下反転（`刃先` 上・`棟` 下、断面図ラベルは正立逆順配置）し、水面ラベルへ `棟下・逆さ入水` を表示する。
- **実水没セグメント限定の温度連動沸騰泡（`MAX_BUBBLES = 8,100`・実面積比例＋リアルタイム温度連動）**
  - 刀身 360 分割（本体 260＋切先 100）の実画面座標を `waterY` と照合し、セグメント番号ではなく**物理表面積（`dxMm × 身幅`、`segAreaW` / `subSegCdf` 二分探索）に比例して発生位置を抽出**することで、高密度分割の切先へ泡が集中する現象を構造的に排除する。
  - 各泡の発生判定はリアルタイム局所 2D 表面温度（Worker ライブ並列時は毎フレーム転送される `70×10` `surfThumb` を `Physics.sampleSurfTemp` で参照）が沸騰開始閾値（`max(92℃, waterTemp + 32℃)`）を超える部位のみとし、薄肉で先に冷える切先や刃先から自然に泡が停止する。発生量・泡サイズ・上昇速度・持続時間も `boilPow` と局所温度に連動。
- **Web Audio プロシージャル音響エンジン（`Sound` モジュール・外部音声ゼロ）**
  - ヘッダーの `#btnSoundToggle`（🔊 / 🔇）でミュート切替可能（`localStorage` キー `katana_zubuyaki_sound_v1` に保存・初期値 ON・ON 切替時に確認チャイム `playToggleOn` 再生）。
  - `masterGain` → `DynamicsCompressorNode`（未対応環境は直結フォールバック）で小型スピーカーでも聴き取りやすく歪みゼロの出力を実現。正規化済みのピンク／ホワイト／ブラウンノイズを層別合成。
  - グローバル capture フェーズ操作リスナー（`pointerdown` / `touchstart` / `touchend` / `click` / `keydown`）＋ `navigator.audioSession.type = "playback"` ＋ サイレント WAV `<audio>` / 1 サンプル無音バッファ起動 ＋ `suspended` / iOS `interrupted` 復帰（`runWhenRunning` 非同期待機）により、初回クリックや iOS 消音スイッチ環境での音落ちを防止。バックグラウンド非表示時（`visibilitychange`）は自動消音。
  - **連続音（`updateContinuous`）**：
    - `FORGE_HEATING`：火床距離（`distNorm`）連動の主唸り（ピンクノイズ）・胴鳴り（ブラウンノイズ）・上昇気流ヒス（ホワイトノイズ＋3.2Hz LFO）・松炭のはぜ音（クラックル）。※過熱時のサイレン／高音シマー発振器は不使用。
    - `HEATING`：中程度の炉鳴り＆クラックル。
    - `SUBMERGING` / `QUENCHING`：水温（`waterTemp`）連動の沸騰帯域周波数（`950〜2750 Hz`）、実水没率（`subRatio`・`QUENCHING` 中は拡大時も `>= 0.85` 保証）・`Physics.sampleBoilStats()` の **`boilPow`（2D 表面温度ベース沸騰強度）**・蒸気量（`meanVapor`）・濡れ率（`meanWet`）連動の蒸気膜音・ピンクノイズ泡揺らぎ（7.2Hz LFO）・気泡ポップ音。`boilPow <= 0.004` で自然に消音し、音の持続時間も刀身温度に連動。
  - **ワンショット音（`runWhenRunning` 経由）**：点火音（`playIgnite`）、入水飛沫＆温度連動蒸気ジュワー音（`playSplash(boilPow)`・`subRatio >= 0.06` で 1 回のみ再生、低温時は水音のみ）、水揚げ音（`playLift`・排水音＋微かな鋼の響き）、ON 確認チャイム（`playToggleOn`）、鑑定結果音（`playResult`：最上作／上々作・上作・中作以下・**刃切れ破断音**）。

---

## 7. Supabase グローバルランキング・刀身画像ギャラリー仕様（難易度別 Pro / Easy Top 20・各1人1枠 自己ベスト更新）

- **データベース設計（[supabase/schema.sql](file:///home/antigravity/katana-zubuyaki-simulator/supabase/schema.sql)）**
  - テーブル `public.rankings`：
    - `id` (`uuid`, PK), `player_name` (`text`, トリム後 `1〜16` 文字), `score` (`smallint`, `0〜100`), `grade` (`text`, 6 等級固定), `mean_temp` (`numeric(5,1)`), `temp_std` (`numeric(5,1)`), `water_temp` (`numeric(4,1)`), `carbon` (`numeric(4,2)`), `sori_mm` (`numeric(5,1)`), `blade_image` (`text`, NULL 可), **`difficulty` (`text not null default 'easy'`, `'easy' | 'pro'`)**, `created_at` (`timestamptz`)。既存レコードは `default 'easy'` によりすべて Easy ランキングへ自動移行される。
    - 正規化生成列 `player_key text generated always as (lower(trim(player_name))) stored` ＋ 複合一意インデックス **`idx_rankings_unique_player_diff (difficulty, player_key)`** により、難易度ごとに **同一刀工名は DB 上 1 レコードのみ** に制約（Pro と Easy で別々に自己ベストを保持可能）。
    - 画像有無生成列 **`has_image boolean generated always as (blade_image is not null) stored`**（一覧取得時は軽量な `has_image` のみ取得し、画像本体は必要時のみ遅延取得）。
    - 画像形式・容量制約 **`rankings_blade_image_check`**：`blade_image is null or (char_length(blade_image) <= 260000 and blade_image ~ '^data:image/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$')`（テーブル制約および RLS `INSERT` ポリシー双方で検証）。
    - 並び順複合インデックス **`idx_rankings_top_diff (difficulty, score desc, temp_std asc, created_at desc)`**（難易度別・点数降順 → 同点時は温度ムラ `±℃` が少ない順 → 新着順）。
  - **Row Level Security（RLS）＆改ざん防止**：
    - `anon` / `authenticated` には `public.rankings` への `SELECT` と `INSERT` のみ許可し、`UPDATE` / `DELETE` は全面禁止。RLS `INSERT` でも `difficulty in ('easy', 'pro')` を検証。
    - 自己ベスト更新専用 **10 引数 RPC `public.submit_ranking(..., p_blade_image text default null, p_difficulty text default 'pro')`**（`SECURITY DEFINER`, `set search_path = public`）を定義（旧 8 / 9 引数版は DROP して曖昧性を排除）。入力値と画像・難易度を検証し、`ON CONFLICT (difficulty, player_key) DO UPDATE ...` を原子実行する。レスポンスからは肥大化防止のため `blade_image` 本体を除いた `{ status: "inserted" | "updated" | "kept_best", row }` を返却。
- **フロントエンド連携（`SUPABASE_CONFIG` / `Ranking` モジュール）**
  - 公開用 **Project URL** と **Publishable key（`sb_publishable_...`）** を使用（`sb_secret_...` / `service_role` キーは一切使用しない）。
  - `buildHeaders()` は新形式キー（`sb_` 始まり）では `apikey` ヘッダーのみ送信（JWT パースによる 401 回避）、旧 JWT `anon` キーでは `apikey` + `Authorization: Bearer` を送信。
  - `submitScore(..., bladeImage, difficulty)` は 10 引数 `submit_ranking` RPC を優先実行。旧スキーマ（`404` / `PGRST202`）環境では **Pro は誤登録を防ぐためエラー通知、Easy のみ 9 引数 → 8 引数 → REST POST へ自動フォールバック**する。
  - `fetchTop(20, difficulty)` は `difficulty=eq.<diff>` と `has_image` で取得。旧スキーマ（`400` / `42703`）環境では **Pro は空配列（Easy 記録を混在させない）、Easy は旧クエリで継続**し、`dedupeBestByPlayer(rows, diff)` を適用して重複ゼロを保証。
  - `fetchBladeImage(row)` はランキング行クリック時に画像本体を遅延取得してメモリ内 `imageCache` にキャッシュ（同一セッション中の再取得ゼロ）。
  - `url` / `anonKey` 未設定時は `localStorage`（`katana_zubuyaki_rankings_v1`・既存キーなし記録は `'easy'` 扱い）へ自動フォールバック。前回入力した刀工名は `katana_zubuyaki_player_name_v1` へ自動保存・復元。
- **ランキング UI・刀身鑑賞ライトボックス・セキュリティ仕様**
  - **鑑定書モーダル内登録欄（`#evalRankBox`）**：難易度バッジ **`#evalDiffBadge`**（`Pro` / `Easy`）と登録見出し **`#evalRankTitle`** を表示。刀工名入力（`#rankNameInput`・最大 16 文字・`Enter` 送信・スマホズーム防止 `16px`）、登録ボタン（`#btnRankSubmit`・`2048×256` 生成完了を短時間待機して難易度ラベル付き `captureBladeShowcase` を自動添付）、結果ステータス（`#rankSubmitStatus`）。
  - **ランキングモーダル（`#rankingModal`）**：ヘッダー `#btnOpenRanking` および鑑定書 `#btnOpenRankingFromEval` から開閉可能。上部に **Pro / Easy 切替タブ（`#btnRankTabPro` / `#btnRankTabEasy`）** を備え、6 列グリッド（順位・刀工名・点数・等級・条件・**`🗡 鑑賞` ピル**）で表示。画像あり行（`.has-blade`）は **1 クリックで `#bladeViewerModal` を開いて刀身画像を鑑賞**可能。
  - **刀身鑑賞モーダル（`#bladeViewerModal`）**：難易度・刀工名・点数・条件ヘッダー、`🔍 拡大 (2x)` / `全体表示` トグル（画像クリックでも切替可能）、画像ダウンロードボタン（`#btnBladeDownload`）、読み込み状態表示（`#bladeViewerStatus`）、背景クリック／`Escape` 閉鎖。
  - **XSS 防止**：刀工名・等級・ステータスなど全動的文字列を `document.createElement` + `textContent` のみで描画し、画像 URL も `isValidImageDataUrl()` で検証（`innerHTML` 未使用）。

---

## 8. UI・タイポグラフィ・レスポンシブ仕様（デスクトップ / iPad / スマホ縦横・全 100 DOM ID）

- **デスクトップ / iPad レイアウト（幅 `> 720px` かつ 高さ `> 520px`）**
  - **上部 HUD（2 段構成）**：タイトル `22px` 太字・バッジ `14.5px`（脱炭警告 `.badge.err` 対応）・音量ボタン `#btnSoundToggle`・ランキングボタン `#btnOpenRanking`・モード切替 `15px`、6 均等グリッド計器カード（ラベル `13.5px`・数値 `21px`・「火色で判断」`18px`）。
  - **中央ビューポート**：火色見本 `#forgeGuide`（`Pro | Easy` 切替 `.diff-switch`・タイトル `#forgeGuideTitle`・バー `480×18`・1 行目盛り・ヒント `#forgeGuideHint`、Pro 加熱中は `.pro-blind` でバー／目盛り／ヒントを自動非表示）、火床ハンドルピル（`28cm` / `40cm` 動的表記・高さ `30px`・`15px` 太字）、水面ラベル `16px`、8 層断面図インセット `#sectionInset`、採点モーダル `#evalModal`（難易度バッジ `#evalDiffBadge`・過熱 `880℃/900℃` 境界グラフ・ランキング登録欄）、ランキングモーダル `#rankingModal`（Pro/Easy タブ付き Top 20 リスト）、刀身鑑賞モーダル `#bladeViewerModal`。
  - **下部コントロール・ドック（CSS Grid 構成・`#controlDrawer` は `display: contents`）**：上段にスライダー（火床ゲーム 3 列／シミュレータ 4 列）、シミュレータ時のみ 2 段目にコンパクトな環境スライダー行 **`#simEnvRow`**（**水温ゆらぎ・対流** `0〜100%` / **炉加熱ムラ** `±0〜30℃` / **入水角度** `-10〜+10°`、3 列）、最下段 1 行に全操作ボタン（`#btnForgeDiff` は火床ゲーム専用、`#btnFlipMune` はシミュレータ専用、`#btnPolish` 研ぎ仕上げ切替、`#lightSlider` / `#lightVal` 鑑賞光源角度、`#btnToggleDrawer` は非表示）。
- **スマートフォン完全対応レイアウト（縦画面 `<= 720px` または 横画面 `<= 520px` 高さ）**
  - **ボトムシート設定ドロワー**：下部固定バーを親指 1 行の主要アクションバー（`#btnStart` 拡大配置・`#btnShowEval`・`#btnReset`・`#btnToggleDrawer` `⚙ 設定`）へ集約し、全スライダー（`#simEnvRow` は縦 `1fr`・横 `2列`）と補助ボタン（`#btnFlipMune` / `#btnForgeDiff` / `.light-ctrl` は `grid-column: 1 / -1` で全幅配置）をスライド式ボトムシート `#controlDrawer` へ格納。
  - **縦画面（例：`390×844`）**：ヘッダー 1 行収容（横はみ出しゼロ）・6 計器 3×2 グリッド・`.forge-guide-head` の `[Pro | Easy]` 折り返し中央揃え。
  - **横画面（例：`844×390`）**：`#forgeGuide` をコンパクトな横 1 行レイアウト（`[Pro | Easy]` + `240×11` バー、Pro 加熱中は `[Pro | Easy]` + タイトルのみ）とし、刀身との重なりをゼロ化。
  - **スマホ向け視界・操作配慮**：断面図インセットはスマホ起動時デフォルト OFF（ドロワーからいつでも ON 可能、`scale(0.68)` 縮小配置）。火床はコンパクト寸法＋左右画面端クランプを適用。
- **自由ズーム＆パン**
  - 5 段階ボタン（`1.0x / 3.0x / 6.0x / 10.0x / 16.0x`）＋ 2 本指ピンチ／ホイールズーム（`1.0x 〜 20.0x`）＋ドラッグパン、`1.65x` 以上の停止時にネイティブ Retina 1:1 タイル（最大 `2560×960`）自動精細化。
- **全 100 DOM ID 一覧（HTML / JS 1:1 完全一致）**
  - `diagBanner`, `resBadge`, `phaseBadge`, `btnSoundToggle`, `btnOpenRanking`, `btnModeGame`, `btnModeSim`, `soriBreakdown`, `soriVal`, `edgeTempVal`, `muneTempVal`, `coreThreshLabel`, `coreTempVal`, `timeLabel`, `timeVal`, `riskVal`, `mainCanvas`, `forgeGuide`, `btnDiffPro`, `btnDiffEasy`, `forgeGuideTitle`, `fireColorBar`, `forgeGuideSweet`, `forgeGuideHot`, `forgeGuideHint`, `evalModal`, `evalDiffBadge`, `evalGrade`, `evalScore`, `btnEvalClose`, `evalSub`, `evalPenaltyBanner`, `evalUniform`, `evalChoji`, `evalBoshi`, `evalHealth`, `evalTempSummary`, `evalTempCanvas`, `evalTips`, `evalRankBox`, `evalRankTitle`, `rankNameInput`, `btnRankSubmit`, `rankSubmitStatus`, `btnOpenRankingFromEval`, `btnEvalRetry`, `sectionInset`, `sectionCanvas`, `drawerBackdrop`, `controlDrawer`, `btnDrawerClose`, `slidersRow`, `heatSliderCard`, `heatVal`, `heatSlider`, `waterVal`, `waterSlider`, `carbonVal`, `carbonSlider`, `preSoriVal`, `preSoriSlider`, `simEnvRow`, `waterFluctVal`, `waterFluctSlider`, `heatSpreadVal`, `heatSpreadSlider`, `entryTiltVal`, `entryTiltSlider`, `btnFlipMune`, `btnForgeDiff`, `btnSeed`, `btnSpeed`, `btnZoom`, `btnPolish`, `lightSlider`, `lightVal`, `modeTemp`, `modeVapor`, `btnSection`, `btnStart`, `btnShowEval`, `btnReset`, `btnToggleDrawer`, `rankingModal`, `rankingSourceBadge`, `btnRankTabPro`, `btnRankTabEasy`, `btnRankingRefresh`, `btnRankingClose`, `rankingStatus`, `rankingList`, `bladeViewerModal`, `bladeViewerTitle`, `bladeViewerMeta`, `btnBladeZoom`, `btnBladeDownload`, `btnBladeViewerClose`, `bladeViewerBody`, `bladeViewerStatus`, `bladeViewerImg`

---

## 9. 真・物理エンジン（r5.0）ベンチマーク基準値（0.78%C / Node VM 計測）

### 9.1 同一条件でのシード個体差（`810℃ / 28℃ / 0.78%C`, `waterFluct=0.5`, `heatSpread=±12℃`, `entryTilt=0°`）
| シード | 計算時間 | 平均焼刃高さ `meanH` | 乱れ幅 `stdH` | 区間差 `zRng` | 刃縁硬化率 | 棟角硬化率 | 切先硬化率 | 反り | 焼き割れリスク |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1337** | 7,974 ms | **55.6 %** | 23.0 % | 19.6 % | 100 % | 48.8 % | 73.9 % | +15.62 mm | 26.96 % |
| **2026** | 6,193 ms | **39.7 %** | 19.3 % | 35.9 % | 100 % | 32.7 % | 89.5 % | +11.11 mm | 23.47 % |
| **777** | 5,979 ms | **34.0 %** | 8.8 % | 12.4 % | 100 % | 28.0 % | 52.0 % | +10.56 mm | 22.38 % |
| **42** | 5,966 ms | **36.9 %** | 13.2 % | 14.0 % | 100 % | 26.4 % | 59.4 % | +11.96 mm | 23.12 % |
| **999** | 6,012 ms | **31.8 %** | 5.9 % | 6.2 % | 100 % | 20.3 % | 52.8 % | +10.67 mm | 21.76 % |
| **3141** | 6,477 ms | **33.1 %** | 5.3 % | 6.0 % | 100 % | 38.2 % | 67.3 % | +10.04 mm | 22.48 % |
> 平均焼刃高さレンジ：`31.8% .. 55.6%`（変動幅 **`23.8%`**、全 6 シードで刃縁硬化率 `100%`、穏やかな互の目丁子〜華やかな重花丁子まで自然に多様化）。

### 9.2 加熱温度・水槽水温・Phase 3 環境パラメータ＆棟下入水スイープ（シード 1337 / 0.78%C）
| 条件 | 計算時間 | `meanH` | `stdH` | `zRng` | 刃縁硬化率 | 棟角硬化率 | 反り | リスク |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **低温 `760℃ / 28℃`** | 8,517 ms | 35.0 % | 29.6 % | 64.6 % | 74.0 % | 21.9 % | +10.29 mm | 15.94 % |
| **標準 `810℃ / 28℃`** | 7,974 ms | 55.6 % | 23.0 % | 19.6 % | 100 % | 48.8 % | +15.62 mm | 26.96 % |
| **過熱 `865℃ / 28℃`** | 5,575 ms | 65.3 % | 23.5 % | 37.6 % | 100 % | 52.4 % | +15.85 mm | 37.42 % |
| **冷水 `810℃ / 10℃`** | 5,690 ms | 78.3 % | 22.5 % | 23.0 % | 100 % | 68.1 % | +19.24 mm | 37.65 % |
| **温水 `810℃ / 50℃`** | 5,667 ms | 33.0 % | 8.3 % | 8.7 % | 100 % | 23.0 % | +10.21 mm | 18.37 % |
| **`waterFluct = 0.0`（静水）** | 5,882 ms | 53.4 % | 22.3 % | 17.8 % | 100 % | 46.5 % | +15.32 mm | 26.59 % |
| **`waterFluct = 1.0`（強対流）** | 8,559 ms | 60.9 % | 24.1 % | 22.7 % | 100 % | 51.0 % | +16.38 mm | 27.80 % |
| **`entryTilt = +10°`（切先先行）** | 6,791 ms | 66.8 % | 23.4 % | 26.7 % | 100 % | 49.6 % | +19.54 mm | 30.11 % |
| **棟下入水（皆焼 `810℃ / 28℃`）** | 5,952 ms | 61.9 % | 18.7 % | 20.3 % | 100 % | **68.3 %** | +16.11 mm | 29.62 % |

### 9.3 火床ゲーム均一加熱採点検証（シード 1337 / 水温 28℃ / 0.78%C）
| 均一加熱温度 | 総合点（等級） | 均一性 | 重花丁子 | 帽子 | 健全性 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **760 ℃（生焼き寄り）** | **47 点（失敗作）** | 11 | 15 | 6 | 15 |
| **812 ℃（適温ど真ん中）** | **99 点（最上作）** | 35 | 35 | 14 | 15 |
| **890 ℃（過熱粗粒）** | **0 点（失敗作）** | 1 | 2 | 5 | 6 |

### 9.4 火床ゲーム：上下距離別加熱特性（40cm Easy 火床・炉温 980℃ 基準）
| 距離 `forgeDistNorm` | 表示ラベル | 火力倍率 | 15秒往復到達目安 | 静止平衡上限 | 用途・特徴 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **0.00** | 強火・近 | 1.40× | ~843 ℃ | 約 960 ℃ | 序盤の素早い予熱（900℃ 超え粗粒ペナルティに注意） |
| **0.35（初期値）** | 中火 | 1.04× | ~780 ℃（21〜23秒で適温帯） | 約 953 ℃ | 標準の往復加熱・刃〜棟差 約 20℃ |
| **0.70** | 弱火・遠 | 0.55× | ~604 ℃ | 約 932 ℃ | 仕上げの微調整・均一包み込み輻射 |
| **1.00** | 休め・徐冷 | 0.05× | 過熱時 約 -4.5 ℃/s 降温 | 約 709 ℃ | 過熱リカバリー＆熱拡散によるムラ均し（※900℃超の粗粒は不可逆） |

### 9.5 リアルタイム・アニメーション高速化ベンチマーク（Node VM 実測）
- `prepareStepConstants` で `staticMfbArr` / `wakeCoeffArr` / 逆ノーズ時間 `invTauNose0..3Arr` を事前計算＋定数ループ外巻き上げ＋インラインクランプを実施し、`stepNosePhase` 単体 **`63.49 ms → 46.03 ms`**・一括本計算（シード 1337） **`6,410 ms → 3,567 ms`**（反り `+15.62 mm` ビット一致）へ高速化。
- アニメーション専用軽量光学パス（`560 × 64` `animCanvas`、`W <= 640` で 4 タップ温水ぼかし省略）により、1 フレーム光学描画を **`151.35 ms → 21.53 ms`（匂口、7.0 倍速）** / **`56.08 ms → 10.49 ms`（蒸気膜、5.3 倍速）** / **`151.35 ms → 11.71 ms`（火床加熱、12.9 倍速）** へ短縮。
- さらに `SUBMERGING`〜`QUENCHING` の全物理・ライブ光学を `simWorker`（`liveInit` / `liveStep`）へ完全オフロードし、メインスレッド側の焼入中負荷を `putImageData` + Canvas 描画のみ（`< 2 ms`）へ削減。

### 9.6 茎（`-200〜0 mm`）連続物理連成・到達距離ベンチマーク（シード 42 / 0.78%C / Node VM 計測）
| 条件 | 区元一致（刀身 `ix=0` ⇔ 茎右端） | 刃方到達距離（`nkMart > 0.35` / `> 0.15`） | 茎方向プロファイル（刃方 `0 / 10 / 20 / 30 / 40 mm`） |
| :--- | :---: | :---: | :--- |
| **標準 `810℃ / 15℃`** | `0.90 ⇔ 0.90`（完全一致） | **`33 mm` / `35 mm`** | `0.90 → 0.89 → 0.88 → 0.50 → 0.00`（ハバキ下貫通・生ぶ茎上部で自然な焼き落とし） |
| **高温 `830℃ / 18℃`** | `0.90 ⇔ 0.90`（完全一致） | **`38 mm` / `41 mm`** | `0.90 → 0.88 → 0.88 → 0.87 → 0.31`（より深い茎焼き込み） |
| **低温・温水 `780℃ / 28℃`** | `0.65 ⇔ 0.65`（完全一致） | **`18 mm` / `25 mm`** | `0.65 → 0.58 → 0.33 → 0.00 → 0.00`（ハバキ下際で短く収束） |
