# TMG-Windows — Time Mini Game Studio

IDE สร้างเกมบนเว็บสำหรับภาษา TSL และเอนจิน TME สำหรับ Windows

## ภาพรวม

TMG-Windows รวมเซิร์ฟเวอร์โปรเจกต์ Node.js กับหน้าเว็บ editor และหน้าต่างเดสก์ท็อปไว้ด้วยกัน มีระบบแก้โค้ด preview/hot reload จัดการโปรเจกต์ เครื่องมือ pixel/map/tileset profiler และการควบคุม Spotify หน้าต่างเปิดผ่าน shared TMA-Windows ที่ดึงจาก release ของ TMA-Windows

## ฟีเจอร์

- แก้โค้ด TSL พร้อม syntax highlighting, autocomplete และ diagnostics
- รันเกม TME พร้อม preview แบบเรียลไทม์และ hot reload
- สร้าง/เปิด/ตั้งค่าโปรเจกต์ มี file explorer และเทมเพลต TME/TSL ในตัว
- เครื่องมือ Pixel editor, Tile map และ Tileset
- Profiler วัด FPS, CPU, RAM และเวลาแยกตามฟังก์ชัน (GPU telemetry แสดงเมื่อมีข้อมูลจากระบบ)
- ควบคุม Spotify และตัวเล่นแบบฝัง
- ใช้ shared TMA-Windows และ Widevine sidecar เมื่อมี
- ทำงานที่ localhost พอร์ต `8652` (`TMG_PORT`)
- Export เกมเป็น Windows package และ Linux package เมื่อมี runtime ที่ฝังมา

## ความต้องการ

- Windows 10/11 x64
- Node.js 18.17 ขึ้นไป
- GitHub Actions `windows-latest` สำหรับ build/release หรือ release asset ของ TMA-Windows สำหรับ `.\build.ps1` ในเครื่อง

## วิธีรัน

```powershell
.\install.bat          # ติดตั้งไปที่ %USERPROFILE%\TMWorks\tmg และแทนที่ของเดิมถ้ามีอยู่แล้ว
& "$env:USERPROFILE\TMWorks\tmg\run-tmg.bat"
```

หรือรันจากโฟลเดอร์ bundle โดยตรง:

```powershell
.\run-tmg.bat
```

ตัว launcher จะเริ่มเซิร์ฟเวอร์ Node รอ `/api/health` แล้วเปิดหน้าต่าง `tma.exe` ด้วย `--app-id TMG --size 1280x720 --open-url`

## build บน GitHub

workflow ของ GitHub Actions จะติดตั้ง Node.js ดึง release asset ล่าสุดของ TMA-Windows โดยอัตโนมัติ แพ็ก TMG รอบ runtime นั้น แล้ว สร้าง release ไม่มีการ build Chromium ใน repo นี้

- repository: `https://github.com/TM-Forge/TMG-Windows`
- workflow: `.github/workflows/build-release.yml`
- trigger: `workflow_dispatch` (สั่ง build เองผ่าน GitHub Actions)
- asset ที่ได้: `tmg-windows-<version>.zip` พร้อม `.sha256`

ในเครื่องสามารถใช้ `.\build.ps1` ซึ่งจะดึง TMA-Windows จาก release เมื่อไม่มี staged runtime

## asset ของ release

`tmg-windows-<version>.zip` มี bundle `tmg-<version>/` ที่รันได้ ประกอบด้วย:

- TMA-Windows runtime (`tma.exe`, `content_shell.pak`, DLL, `locales/`, `WidevineCdm/` ถ้ามี)
- `tma-linux/` สำหรับ Export Linux เมื่อมี release ของ TMA-Linux
- `server/`, `public/`, `tool/`, `TME/`, `TSL/`
- `run-tmg.bat`, `run-tmg.ps1`, `install.bat`, `install.ps1`
- `APP_VERSION`, `LICENSE`, `api.json`, `tsl-api.json`, `favicon.svg`

ในแอปสามารถใช้เมนู **Export → Export Windows / Export Linux** เพื่อ build เกมแล้วแพ็กเป็นโฟลเดอร์และไฟล์ archive ไว้ใน `exports/` ของโปรเจกต์ โดย Export Windows ใช้ TMA-Windows runtime ที่ฝังมาในตัว TMG

## การตั้งค่า

| ตัวแปร | ค่าเริ่มต้น | คำอธิบาย |
|---|---|---|
| `TMG_PORT` | `8652` | พอร์ต HTTP ของเซิร์ฟเวอร์ TMG |
| `TMG_HOME` | `%USERPROFILE%\.tmg-studio` | ตำแหน่งเก็บข้อมูล TMG |

## repo ที่เกี่ยวข้อง

- [TMA-Linux](https://github.com/TM-Forge/TMA-Linux)
- [TMA-Windows](https://github.com/TM-Forge/TMA-Windows)
- [TMB-Linux](https://github.com/TM-Forge/TMB-Linux)
- [TMG-Linux](https://github.com/TM-Forge/TMG-Linux)
- [TML-Linux](https://github.com/TM-Forge/TML-Linux)
- [TMS-Linux](https://github.com/TM-Forge/TMS-Linux)
- [TMSystem](https://github.com/TM-Forge/TMSystem)

## สัญญาอนุญาต

GPL-3.0-or-later ดูรายละเอียดได้ที่ [LICENSE](LICENSE)
