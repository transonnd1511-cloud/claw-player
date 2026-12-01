# Claw Player — Sources Repository (`sources` branch)

Nhánh này quản lý độc lập các `source_repo.json` và plugin scripts (không chứa mã nguồn Flutter app).

## URL nguồn chính thức
Dán URL sau vào tab **Sources** trong app Claw Media:

```text
https://raw.githubusercontent.com/transonnd1511-cloud/claw-player/sources/source_repo.json
```

## Kiểm tra plugin bằng CLI trước khi commit/push
Từ thư mục app chính (`/home/sontpn/SonTPN-Work/Berimp/Claw-Web`):

```bash
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getHome 1
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js search "naruto" 1
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getDetail "<slug>"
node devtools/cli/claw-test.mjs ../claw-player-sources/plugins/kkphim.js getStream "<slug>::0::<epSlug>"
```
