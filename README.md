# BT Battery Widget

**DualSense（PS5コントローラー）と Bluetooth 機器のバッテリー残量を、Mac 純正そっくりの常駐デスクトップウィジェットで表示する。**

A floating, native-style macOS desktop widget that shows the battery level of your DualSense controller and Bluetooth devices (Magic Keyboard / Trackpad, headphones, mice…) — always on top, frosted glass, right-click to configure.

> コード知識ゼロから、AI（Claude）に書かせて人間が「裁いて」仕上げた実験プロジェクト。Xcode 不要・Apple Developer 登録不要。`swiftc` 一発で動く。

![screenshot](docs/screenshot.png)

---

## できること / Features

- 🎮 **DualSense（PS5）のバッテリー残量** … `GameController` フレームワークから取得
- 🔋 **Bluetooth HID 機器の残量** … Magic Keyboard / Magic Trackpad / マウス / ヘッドホンなど（`ioreg` から取得）
- ⚡ 充電中はボルトアイコンに変化
- 🪟 **常に最前面のフローティング窓**・Mac 純正バッテリーウィジェットの見た目（すりガラス＝`NSVisualEffectView` / 連続曲線の角＝squircle）
- ✋ **ドラッグで移動**、**右端をドラッグで幅を伸縮**（右端でカーソルが ⟷ に変わる）
- 🖱 **右クリックメニュー**で全部カスタム＆保存：
  - 機器ごとに表示 / 非表示
  - 幅（狭い〜最大）
  - 文字サイズ（小〜特大・余白も比例）
  - 透明度（くっきり〜かなり透ける）
- 🪶 軽量・60 秒ごとに更新・Dock に出ない常駐（accessory）アプリ

設定は `~/Library/Application Support/BTBatteryWidget/config.json` に保存される。

---

## 必要なもの / Requirements

- macOS（Apple Silicon / Intel どちらも）
- **Xcode Command Line Tools のみ**（`xcode-select --install`）。フル Xcode も Apple Developer 登録（年 $99）も不要。

---

## 使い方 / Build & Run

```sh
# 1. ビルド
swiftc widget.swift -o dualsense-widget

# 2. 起動
./dualsense-widget
```

### ログイン時に自動で起動させる（おすすめ）

```sh
./install.sh      # ビルド + ログイン項目（LaunchAgent）に登録
./uninstall.sh    # 解除
```

終了したいときはウィジェットを右クリック →「終了」。

> おまけ：`main.swift` は同じバッテリー取得ロジックを使った**メニューバー版**（`swiftc main.swift -o dualsense-battery`）。ウィジェット版（`widget.swift`）が本命。

---

## 仕組み / How it works

- **DualSense** … `GCController.controllers()[].battery` から残量と充電状態を読む。
- **Bluetooth 機器** … `ioreg -r -l -k BatteryPercent` の出力を解析し、`"Product"`（機器名）と `"BatteryPercent"` を拾う。

この `ioreg` のサブプロセス起動は **App Store のサンドボックスでは禁止**されるため、本アプリは **App Store ではなく直接配布**（ソース / 署名済みアプリ）向け。Apple 純正ウィジェット API（通知センター内）を使うには Xcode 拡張が必要で、本プロジェクトは「Command Line Tools だけでどこまで純正に寄せられるか」を試したもの。

## 制限 / Limitations

- **macOS がバッテリーを公開していない機器は表示できない**（誰が作っても、Apple 純正でも無理）。
  例：レシーバー / ドングル経由で繋いだトラックボールなどは macOS から残量が見えない。
- 表示できるのは macOS が認識している DualSense と Bluetooth HID 機器。

---

## ライセンス / License

MIT License — see [LICENSE](LICENSE). 自由に使って・改変して・再配布して OK。

## 作者 / Author

Built by **Sei** — コードはほぼ全部 AI（Claude）に書かせ、設計・調整・最終判断を人間がやった "vibe coded" プロジェクト。
