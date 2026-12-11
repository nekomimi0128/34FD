# 34FD ブートセクタ試作

16bitリアルモードの512バイトブートセクタ。BIOS（int 10h）で
「34FD」とプロンプト「34> 」を表示し、int 16h でキー入力を受けて
エコーバックする。Enterで新しいプロンプト行、Backspaceで1文字消去
（プロンプト自体は消えない）。

まだカーネル読み込みも 34xFS もない。あくまで起動の第一歩。

## ファイル

- `boot.asm` … NASMソース
- `boot.bin` … アセンブル済みブートセクタ（512バイト、末尾 55 AA）
- `34fd.img` … 1.44MBフロッピーイメージ（先頭512バイトがブートセクタ、残りゼロ）
- `verify_qemu.py` … ヘッドレスQEMU検証スクリプト
- `screenshot-boot.png` / `screenshot-echo.png` … 検証時の画面
- `vga-text.txt` … VGAテキストバッファ（0xB8000）のデコード結果

## ビルド

```sh
nasm -f bin -o boot.bin boot.asm
dd if=/dev/zero of=34fd.img bs=512 count=2880
dd if=boot.bin of=34fd.img bs=512 count=1 conv=notrunc
```

## 実行（QEMU）

```sh
qemu-system-i386 -fda 34fd.img -boot order=a
```

## 検証（ヘッドレス）

```sh
python3 verify_qemu.py
```

QEMUを `-display none` で起動し、monitor経由で screendump と
VGAテキストメモリ取得、`sendkey` でのキー入力（h i Enter 3 4 x Backspace）
を行い、画面が次の通りになるか判定する。

```
34FD
34> hi
34> 34
```

2026-12-11 検証済み: CHECK PASS（NASM 2.16.01 / QEMU 8.2.2）。
コード＋データは143バイト／510バイト使用。

注意: このVMには元々 nasm / qemu が入っておらず apt で入れた。
VM交換で消える可能性があるので、その場合は再インストールが要る。
