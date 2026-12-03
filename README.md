# Ground

DJ 用のバックグラウンド動画を作る macOS 用ソフトウェアです。曲を読み込み、BPM に合わせてタイムラインにシーン(クリップ)を並べ、模様(Generator)を最大 2 レイヤー重ねて、Glass・Kaleidoscope などのエフェクトと Bloom・Trails などの仕上げをかけ、曲の音やビートに反応させます。できた映像は 4K / 60fps / ProRes まで書き出せ、ループ素材として継ぎ目なく書き出すこともできます。

Tidy TL の映像トラック(Visuals)の上位互換として作っています。

## 動かし方

1. Xcode で `Ground.xcodeproj` を開きます。
2. ⌘R で実行します。

対応 OS は macOS 27 以降です。

## 構成

- `Ground/App` アプリ本体・配色
- `Ground/Audio` 曲の読み込み・帯域ごとの音量解析
- `Ground/Model` シーン(Generator・エフェクト・仕上げ)、パレット、プリセット、タイムライン
- `Ground/Render` Metal の描画(`GroundShaders.metal`)とプレビュー
- `Ground/Export` 動画の書き出し
- `Ground/Project` プロジェクトファイル(.ground)の保存と読み込み
- `Ground/UI` 画面
