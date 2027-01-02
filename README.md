# うたメモ

iPhone用の、歌詞と歌声のメモアプリ。

- 曲1つがフォルダ1つ（`song.json`、`lyrics.txt`、録音の `.m4a`）。アプリの Documents に入り、「ファイル」アプリからも見える。
- 録音は `.caf` で録り、終わってから `.m4a` にする。途中で落ちても、次に開いた時に拾い直す。
- 組み立ては GitHub Actions の Mac。`UtaMemo-ipa` に署名なしの ipa ができる。Sideloadly などで自分の Apple ID を使って入れる。
- `bundle id` を変えると別のアプリ扱いになり、前の歌詞と録音は見えなくなる。変えない。
- 配る時は `project.yml` の `MARKETING_VERSION` を上げ、コミット文に `[release]` を付けて main に push する。
