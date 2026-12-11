# 34FD ブート＋カーネル試作（第2段）

16bitリアルモード。ブートセクタが int 13h で後続セクタからカーネルを
`1000:0000` に読み込んでジャンプし、カーネルが「34FD kernel」と
プロンプト「34> 」を表示してキー入力をエコーバックする。
Enterで新しいプロンプト行、Backspaceで1文字消去（プロンプト自体は消えない）。

まだコマンドも 34xFS もない。カーネルが起動することの証明まで。

## 構成

- `boot.asm` … ブートセクタ（512バイト、末尾 55 AA）。
  LBA 1 以降の `KERNEL_SECTORS` セクタを1セクタずつ LBA→CHS 変換
  （80シリンダ・2ヘッド・18セクタ/トラック）して読み込む。
  トラック／ヘッド境界を跨いでも読める。失敗時はリセットして3回まで再試行し、
  それでも駄目なら「34FD load error」を出して止まる。
  カーネルへはブートドライブ番号を DL に入れて渡す
- `kernel.asm` … カーネル本体（`1000:0000`、org 0）。
  バナー表示とプロンプト＋エコーバック
- `build.sh` … ビルド一式。kernel.bin の実サイズからセクタ数を計算して
  `-DKERNEL_SECTORS=n` でブートセクタに渡すので、カーネルが育っても
  boot.asm を触らなくてよい
- `boot.bin` / `kernel.bin` … アセンブル済みバイナリ
- `34fd.img` … 1.44MBフロッピーイメージ
  （セクタ0=ブート、セクタ1以降=カーネル、残りゼロ）
- `verify_qemu.py` … ヘッドレスQEMU検証スクリプト
- `screenshot-boot.png` / `screenshot-echo.png` … 検証時の画面
- `vga-text.txt` … VGAテキストバッファ（0xB8000）のデコード結果

## ビルド

```sh
bash build.sh
```

nasm が必要（Codespaceなら `sudo apt install -y nasm`）。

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
34FD kernel
34> hi
34> 34
```

2026-12-11 検証済み: CHECK PASS（NASM 2.16.01 / QEMU 8.2.2）。
ブートセクタはコード＋データ163バイト／510バイト使用、カーネルは155バイト（1セクタ）。
カーネルを40セクタ（20KB）に水増しした変種でも PASS 済みで、
トラック／ヘッド境界を跨ぐ読み込みが動くことを確認した。

注意: このVMには元々 nasm / qemu が入っておらず apt で入れた
（mirror.cogentco.com が詰まるので azure.archive.ubuntu.com のみで更新した）。
VM交換で消える可能性があるので、その場合は再インストールが要る。
