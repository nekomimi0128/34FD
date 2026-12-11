# 34FD ブート＋カーネル試作（第3段: シリアルコンソール）

16bitリアルモード。ブートセクタが int 13h で後続セクタからカーネルを
`1000:0000` に読み込んでジャンプし、カーネルが「34FD kernel」と
プロンプト「34> 」を表示して入力をエコーバックする。
Enterで新しいプロンプト行、Backspace/DELで1文字消去（プロンプト自体は消えない）。

出力は VGA テキスト画面と COM1 シリアル（115200 8N1）の両方へ。
入力は PS/2 キーボード（int 16h）とシリアル受信のどちらからでも受け付ける
（ポーリング）。Enter は CR でも LF でも改行扱いで、CRLF の組は1回分。
Codespace のターミナルから直接打ち込むための作り。

まだコマンドも 34xFS もない。コンソールが動くことの証明まで。

## 構成

- `boot.asm` … ブートセクタ（512バイト、末尾 55 AA）。
  LBA 1 以降の `KERNEL_SECTORS` セクタを1セクタずつ LBA→CHS 変換
  （80シリンダ・2ヘッド・18セクタ/トラック）して読み込む。
  トラック／ヘッド境界を跨いでも読める。失敗時はリセットして3回まで再試行し、
  それでも駄目なら「34FD load error」を出して止まる。
  カーネルへはブートドライブ番号を DL に入れて渡す
- `kernel.asm` … カーネル本体（`1000:0000`、org 0）。
  バナー表示とプロンプト＋エコーバック、COM1 初期化と入出力
- `build.sh` … ビルド一式。kernel.bin の実サイズからセクタ数を計算して
  `-DKERNEL_SECTORS=n` でブートセクタに渡すので、カーネルが育っても
  boot.asm を触らなくてよい
- `boot.bin` / `kernel.bin` … アセンブル済みバイナリ
- `34fd.img` … 1.44MBフロッピーイメージ
  （セクタ0=ブート、セクタ1以降=カーネル、残りゼロ）
- `verify_qemu.py` … ヘッドレスQEMU検証（VGA画面＋キーボード入力）
- `verify_serial.py` … ヘッドレスQEMU検証（シリアル入出力）
- `screenshot-boot.png` / `screenshot-echo.png` … 検証時の画面
- `vga-text.txt` … VGAテキストバッファ（0xB8000）のデコード結果

## ビルド

```sh
bash build.sh
```

nasm が必要（Codespaceなら `sudo apt install -y nasm`）。

## 打ち込む（QEMU・シリアル）

Codespace のターミナルから直接プロンプトに打ち込める形。
終了は **Ctrl+A x**。

```sh
qemu-system-i386 -fda 34fd.img -display none -chardev stdio,id=s0,mux=on -serial chardev:s0 -monitor chardev:s0
```

短い形でも打ち込めるが、こちらは Ctrl+A x でも Ctrl+C でも終了できない
（どちらもゲストに届いてしまう。2026-12-11 実測）。
終了するには別ターミナルから `pkill qemu` するしかないので上の形が本命。

```sh
qemu-system-i386 -fda 34fd.img -display none -serial stdio
```

`-nographic` は SeaBIOS のコンソールリダイレクトと混ざって表示が崩れるので使わない。

## 実行（QEMU・画面あり）

```sh
qemu-system-i386 -fda 34fd.img -boot order=a
```

## 検証（ヘッドレス）

```sh
python3 verify_qemu.py    # VGA画面＋sendkey入力
python3 verify_serial.py  # シリアル入出力（pty経由）
```

`verify_qemu.py` は QEMU を `-display none` で起動し、monitor経由で
screendump と VGAテキストメモリ取得、`sendkey` でのキー入力
（h i Enter 3 4 x Backspace）を行い、画面が次の通りになるか判定する。

```
34FD kernel
34> hi
34> 34
```

`verify_serial.py` は pty をターミナル代わりにして上の mux 形式で起動し、
バナーとプロンプト、CR/LF/CRLF の Enter、DEL/BS の消去、エコーバック、
Ctrl+A x での終了まで判定する。QEMU が tty の ONLCR を残すため
カーネルの CRLF は CR CR LF で届く（表示上は問題なし。判定側で正規化している）。

2026-12-11 検証済み: 両スクリプトとも CHECK PASS（NASM 2.16.01 / QEMU 8.2.2）。
ブートセクタはコード＋データ163バイト／510バイト使用、カーネルは293バイト（1セクタ）。
カーネルを40セクタ（20KB）に水増しした変種でも VGA 検証 PASS 済みで、
トラック／ヘッド境界を跨ぐ読み込みが動くことを確認した（第2段時点）。

注意: このVMには元々 nasm / qemu が入っておらず apt で入れた
（mirror.cogentco.com が詰まるので azure.archive.ubuntu.com のみで更新した）。
VM交換で消える可能性があるので、その場合は再インストールが要る。
