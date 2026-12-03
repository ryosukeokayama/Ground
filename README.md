# Ground

DJ 用のバックグラウンド動画を作る macOS 用ソフトウェアです。Tidy TL の映像トラック(Visuals)の上位互換として作っています。

タイムラインの操作(リージョンの置き方・選択・Delete・コピー&ペースト・サイクル・ズーム・取り消し)と画面の並びは Tidy TL と同じです。

## 使い方

1. 曲を読み込みます(File > Import Audio… または Audio の行へドラッグ)。
2. 映像トラック(Visual)で ⌘ + クリック / ⌘ + ドラッグしてリージョンを置きます。
3. リージョンをダブルクリックして、Controls タブで背景(グラデーションか無色)・模様(Generator)・色を決め、Effects タブの Add Effect でエフェクトを重ねます。Finish タブは Bloom・Trails などの仕上げです。Presets メニューから既成の組み合わせを読み込むこともできます。
4. 歌詞トラック(Lyrics)にリージョンを置き、ダブルクリックで文字・フォント・大きさ・揃え・色・質感(Solid / Glass / Outline)を決めます。Fill Height をオンにすると、文字が画面の上から下まで伸びます。Add Lyrics で歌詞を貼り付けると、1 行ずつリージョンになります。
5. 映像トラックの見出しを右クリックして Add Effect Track Below を選ぶと、その下にエフェクトトラックが入ります。リージョンを置いてダブルクリックし、Flash(全体の点滅)・Segment Flash(左上・右上や 4 分割の右からなど一部の点滅)・Hue Invert(低音などで色相が反転)・Glass(模様違い)・Distort(向き違い)から選びます。点滅は Speed Up To でリージョンの終わりに向けて速くでき、ビルドアップに使えます。重なったエフェクトは、下のトラックから順にかかり、上のトラックほど手前になります。
6. プレビューとタイムラインの境界はドラッグで動かせます。上までドラッグするとタイムラインを画面いっぱいに使えます。
7. Output で本番用のウインドウを開き(ダブルクリックでフルスクリーン)、Export Movie で動画に書き出します(4K / 60fps / ProRes、継ぎ目のないループにも対応)。

## 動かし方

1. Xcode で `Ground.xcodeproj` を開きます。
2. ⌘R で実行します。

対応 OS は macOS 27 以降です。

## 構成

- `Ground/App` アプリ本体・配色
- `Ground/Audio` 曲の読み込み・波形・帯域ごとの音量解析
- `Ground/Timeline` タイムライン(Tidy TL と同じ部品)、リージョンの編集画面
- `Ground/Visuals` 模様・エフェクト・仕上げ・パレット・プリセット
- `Ground/Effects` エフェクトトラックのエフェクト(設定・編集画面)
- `Ground/Lyrics` 歌詞の文字(設定・Core Text での描画・編集画面)
- `Ground/Render` Metal の描画(`GroundShaders.metal`)、タイムラインからコマを組み立てる処理、プレビュー
- `Ground/Export` 動画の書き出し
- `Ground/Project` プロジェクトファイル(.ground)の保存・読み込み・取り消し
