<p align="center">
  <img src="docs/icon.png" width="128" alt="Yukimachi Kissa のアイコン">
</p>

<h1 align="center">Yukimachi Kissa</h1>

<p align="center">雪の町の、古い喫茶店。無口な店員さんと話して、本を読んでもらう。<br>「ゆきまち喫茶」（macOS）</p>

<p align="center">
  <img src="docs/night.png" width="380" alt="夜の店。ランプの灯りと、着物の店員さん">
  <img src="docs/day.png" width="380" alt="昼の店。窓の外は雪の町">
</p>

<p align="center">
  <img src="docs/mini-night.png" width="380" alt="小さい窓（夜）。本の題名と進みぐあい、本を持った店員さん">
  <img src="docs/mini-day.png" width="380" alt="小さい窓（昼）">
</p>

---

## できること

- **店員さんと話す** — 返事は AI の Gemma 4 が考えます。会話は Mac の中だけで動き、外には送られません
- **声で話す** — [AivisSpeech](https://aivis-project.com/speech/) があれば自然な声で。なければ Mac に入っている声で話します
- **朗読** — 青空文庫の本を読んでもらえます。5分くらいごとに本を置いて、読んだ場面についてぽつりとひとこと。途中で話しかけることもでき、しおりも残ります
- **6つの表情** — 話の内容に合わせて、表情が変わります。あまり笑いません
- **小さい窓** — ⇧⌘M で、題名と進みぐあい、小さな店員さんだけの窓に。ラジオのかわりに
- **昼と夜** — 右上のボタンで切りかわります

## 必要なもの

| | 大きさ | |
| --- | --- | --- |
| Apple シリコンの Mac、macOS 14 以降 | | メモリは 16GB 以上をおすすめします |
| [Ollama](https://ollama.com/download/mac) | 約 0.7GB | 会話に必要 |
| Gemma 4（`gemma4:e4b`） | 約 9.5GB | 会話に必要。アプリの中からダウンロードできます |
| [AivisSpeech](https://aivis-project.com/speech/) | 約 2.4GB | なくても大丈夫 |

はじめて開くと「開店の準備」の画面が出て、足りないものを順番に案内します。朗読だけなら、Ollama と Gemma がなくても使えます。

それぞれのソフトやモデル、声の利用条件は、配布元のものに従ってください。このアプリには含まれていません。

## ダウンロード

[Releases](../../releases/latest) から `YukimachiKissa.zip` をダウンロードしてください。

Apple の有料の署名を受けていないため、**はじめて開くときだけ** Mac が確認の画面を出します。
一度開こうとしたあと、**システム設定 → プライバシーとセキュリティ** のいちばん下にある **「このまま開く」** を押してください。
くわしい手順は[配布ページ](https://crp45dy5w2-bit.github.io/YukimachiKissa/)にあります。

## 知っておいてほしいこと

- 店員さんは AI です。まちがったことや、ちぐはぐなことを言うことがあります。大事なことは、ほかでも確かめてください
- このアプリがインターネットを使うのは、青空文庫の作品一覧と本を取りにいくときと、Gemma をダウンロードするときです。Ollama と AivisSpeech は、更新の確認や声のデータの用意で、それぞれ通信することがあります
- Gemma は、30分くらい使わないとメモリから降ります。久しぶりに話しかけると、返事まで30秒ほどかかることがあります
- 朗読は、ふりがなのない漢字を読みまちがえることがあります
- 動作の確認は、M6・メモリ 16GB の Mac で行っています

## 自分でビルドする

1. Xcode（16 以降）で `YukimachiKissa.xcodeproj` を開く
2. ⌘R で実行

コマンドでビルドする場合:

```bash
xcodebuild -project YukimachiKissa.xcodeproj -scheme YukimachiKissa -configuration Release build
```

## フォルダの中身

| 場所 | 中身 |
| --- | --- |
| `YukimachiKissa/YukimachiKissaApp.swift` | 画面 |
| `YukimachiKissa/MiniView.swift` | 小さい窓 |
| `YukimachiKissa/Cafe.swift` | 店員さんとの会話と、人柄（`Persona`） |
| `YukimachiKissa/Voice.swift` | 声 |
| `YukimachiKissa/Reader.swift`、`Script.swift` | 朗読と、読み上げ用に文章を整えるしくみ |
| `YukimachiKissa/ShelfView.swift`、`Catalog.swift`、`AozoraText.swift` | 本棚と、青空文庫の一覧・本文 |
| `YukimachiKissa/Setup.swift` | 開店の準備 |
| `YukimachiKissa/BaristaView.swift`、`RoomView.swift` | 店員さんと店の絵（すべてコードで描いています） |
| `docs/` | 配布ページ（GitHub Pages） |
| `Tools/make_icon.swift` | アイコンを描くスクリプト |
| `Tools/package_free.sh` | 配布用の zip を作るスクリプト |

本文は[青空文庫](https://www.aozora.gr.jp/)から読みこんでいます。

姉妹アプリ：[Yukimachi](https://github.com/crp45dy5w2-bit/Yukimachi)（書く）、[Yukimachi Bunko](https://github.com/crp45dy5w2-bit/YukimachiBunko)（読む）、[Yukimachi Timer](https://github.com/crp45dy5w2-bit/YukimachiTimer)（はかる）、[Yukimachi Monitor](https://github.com/crp45dy5w2-bit/YukimachiMonitor)（見る）、[Yukimachi Chord](https://github.com/crp45dy5w2-bit/YukimachiChord)（弾く）、[Yukimachi Tantei](https://github.com/crp45dy5w2-bit/YukimachiTantei)（さがす）、[Yukimachi Kamenoko](https://github.com/crp45dy5w2-bit/YukimachiKamenoko)（眺める）、[Yukimachi Yozora](https://github.com/crp45dy5w2-bit/YukimachiYozora)（見上げる）、[Yukimachi micro.](https://github.com/crp45dy5w2-bit/YukimachiMicro)（のぞく）、[Yukimachi cosmos.](https://github.com/crp45dy5w2-bit/YukimachiCosmos)（見届ける）、[Yukimachi atom.](https://github.com/crp45dy5w2-bit/YukimachiAtom)（くっつける）、[Yukimachi quanta.](https://github.com/crp45dy5w2-bit/YukimachiQuanta)（そそぐ）、[Yukimachi Law](https://github.com/crp45dy5w2-bit/YukimachiLaw)（引く）

## ライセンス

[MIT License](LICENSE)

---

<p align="center"><sub>POWERED BY CLAUDE CODE</sub></p>
