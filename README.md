# TMG-Windows — Time Mini Game Studio

IDE สร้างเกมบนเว็บสำหรับภาษา TSL และเอนจิน TME สำหรับ Windows

## ภาพรวม

TMG-Windows รวมเซิร์ฟเวอร์โปรเจกต์ Node.js กับหน้าเว็บ editor และหน้าต่างเดสก์ท็อปไว้ด้วยกัน มีระบบแก้โค้ด preview/hot reload จัดการโปรเจกต์ เครื่องมือ pixel/map/tileset/sound profiler GitHub push หน้าต่างเปิดผ่าน shared TMA-Windows ที่ดึงจาก release ของ TMA-Windows

## ฟีเจอร์

- แก้โค้ด TSL พร้อม syntax highlighting, autocomplete และ diagnostics (strict validation)
- รันเกม TME พร้อม preview แบบเรียลไทม์และ hot reload
- สร้าง/เปิด/ตั้งค่าโปรเจกต์ มี file explorer และเทมเพลต TME/TSL ในตัว
- เครื่องมือ Pixel editor, Tile map, Tileset และ Sound Tool (สังเคราะห์เสียง, คลิป, โน้ต, export WAV)
- Profiler วัด FPS, CPU, RAM, GPU และเวลาแยกตามฟังก์ชัน
- ใช้ shared TMA-Windows
- ทำงานที่ localhost พอร์ต `8652` (`TMG_PORT`)
- Export เกมเป็น Windows package, Linux package, Web และ Native (Windows `.exe` + TME/TSL `setup.exe`, Linux Wayland + TME/TSL `setup`, Android `.apk`) ด้วย runtime/template ที่ฝังมา
- ตั้งค่า **Studio Name** ใน Project Settings เพื่อกำหนดโฟลเดอร์ติดตั้งของเกมที่ export
- ภาษาไทย/อังกฤษใน UI (สลับได้ที่ File → TMG Settings… → Display language)
- Push to GitHub / Revert commit (ต้องใช้อินเทอร์เน็ตและ Git)

## ทำงานแบบ offline

bundle ของ TMG-Windows ฝังทุกอย่างที่ต้องใช้ตอนรันไว้แล้ว:

- `node.exe` (Node.js runtime สำหรับตัว TMG), `node-linux` (สำหรับ Export Linux) และ `tmg-microphone.exe` (ตัวจับเสียง Windows ของ Sound Tool)
- TMA-Windows runtime (`tma.exe` + DLL/resources) สำหรับหน้าต่างแอปและ Export Windows
- `tma-linux/` สำหรับ Export Linux
- `runtimes/<version>/` (TMR native templates: Linux, Windows executable, Windows setup stub, Android APK template)
- `server/`, `public/` (รวมภาษา ฟอนต์ เอกสาร), `tool/` (รวม Sound Tool), `docs/`, `TME/`, `TSL/` และฟอนต์ Kanit ที่ bake แล้ว

ไม่ต้องติดตั้ง Node.js, TMA หรือ template แยก และไม่ต้องต่ออินเทอร์เน็ตในการใช้งานปกติ — ยกเว้นฟีเจอร์ที่ต้องใช้เครือข่ายโดยตรงเช่น Push to GitHub

Sound Tool อัดเสียงผ่าน server-side native capture (ไม่ใช้ browser microphone permission): Linux ใช้ PipeWire/PulseAudio (`pactl`/`parec`) และ Windows ใช้ `tmg-microphone.exe` ที่ฝังมาใน bundle

## ความต้องการ

- Windows 10/11 x64
- ไม่ต้องติดตั้ง Node.js บนเครื่อง (ฝัง `node.exe` มาใน bundle)
- build จาก source ต้องมี network เพื่อดาวน์โหลด TMA-Windows / TMA-Linux / Node.js release และ TMR runtime release ล่าสุด (หรือใช้ cache ในเครื่อง)
- ตั้งเวอร์ชันทั้งหมดได้ที่ `build-settings.conf` หน้า root ของ repo ก่อน `.\build.ps1` / `.\pack.ps1` / `.\update.ps1`:
  - `APP_VERSION` — เวอร์ชันของ TMG (zip/release)
  - `RUNTIME_VERSION` — `latest` (ค่าเริ่มต้น) จะดึง release ล่าสุดของ TMG-Runtime ตอน build ไปที่ `.tmforge-cache\tmr\<version>` แล้วฝังเข้า bundle `runtimes\<version>\`; หรือ Pin เช่น `1.0.0` ได้ (ไม่เก็บ `runtimes/` ไว้ใน repo root)
  - `NODE_VERSION` — Node.js runtime ที่ฝัง (`22.22.0`; override ชั่วคราวด้วย `$env:TMG_NODE_VERSION = '24.x.y'`)
  - `TMA_VERSION` — release ของ TMA-Windows/TMA-Linux (`latest` หรือ `vX.Y.Z`)
  - `ANDROID_RSA_BITS` — ขนาด RSA key สำหรับสร้าง Android signing key ใหม่ (`2048`, `3072` หรือ `4096`; ค่าเริ่มต้น `2048`)
  pack จะเขียนค่าจริงลง `APP_VERSION`, `RUNTIME_VERSION`, `NODE_VERSION` และคัดลอก `build-settings.conf` เข้า bundle โดยตรง และตรวจว่า Node ตรงกับ `node.exe --version`

## วิธีรัน

```powershell
.\setup.exe            # ตัวติดตั้ง TME/TSL บน TMR (หน้าตาแบบ TMG/TMA)
.\install.bat          # โหมด CLI (หรือตั้ง TMFORGE_CLI_INSTALL=1) ติดตั้งไปที่ %USERPROFILE%\TM-Forge\TMG
& "$env:USERPROFILE\TM-Forge\TMG\run-tmg.exe"
```

`setup.exe` คือตัวติดตั้ง TMG ที่วาดด้วย TME/TSL บน TMR (หน้าตาแบบ TMG/TMA) และสร้างทางลัด `TMG.lnk` บน Desktop และ Start Menu; `install.bat` / `install.ps1` ยังใช้เป็นโหมด CLI ได้ (ตั้ง `TMFORGE_CLI_INSTALL=1` เพื่อข้าม setup.exe)

หรือรันจากโฟลเดอร์ bundle โดยตรง:

```powershell
.\run-tmg.exe
```

ตัว launcher จะเริ่มเซิร์ฟเวอร์ด้วย `node.exe` ที่ฝังใน bundle รอ `/api/health` แล้วเปิดหน้าต่าง `tma.exe` ด้วย `--app-id TMG --size 1280x720 --open-url`

## build บน GitHub

workflow ของ GitHub Actions จะรัน unit tests แล้ว build TMG-Windows โดยฝัง TMA-Windows, TMA-Linux, Node.js (Windows + Linux), TMR templates และตรวจสอบว่า bundle ครบก่อนสร้าง release

- repository: `https://github.com/TM-Forge/TMG-Windows`
- workflow: `.github/workflows/build-release.yml`
- trigger: `workflow_dispatch` (สั่ง build เองผ่าน GitHub Actions)
- asset ที่ได้: `tmg-windows-<version>.zip` พร้อม `.sha256`

ในเครื่องสามารถใช้ `.\build.ps1` (เรียก `.\pack.ps1`) ซึ่งจะดึง TMA-Windows, TMA-Linux และ Node.js release โดยอัตโนมัติ

## asset ของ release

`tmg-windows-<version>.zip` มี bundle `tmg-<version>/` ที่รันได้แบบ offline ประกอบด้วย:

- TMA-Windows runtime (`tma.exe`, `content_shell.pak`, DLL ฯลฯ)
- `tma-linux/` สำหรับ Export Linux
- `node.exe` (Node.js runtime ของ TMG) และ `node-linux` (สำหรับ Export Linux)
- `runtimes/<version>/` TMR native templates (คัดลอกจาก `.tmforge-cache\tmr\<version>` ที่ fetch ตอน build)
- `server/`, `public/` (รวม `lang/`, `fonts/`, `docs/`), `tool/` (รวม `sound/`), `docs/`, `TME/`, `TSL/`
- `run-tmg.exe` (GUI launcher ไม่มีหน้าต่าง terminal), `run-tmg.bat`, `run-tmg.ps1`, `install.bat`, `install.ps1`
- `APP_VERSION`, `NODE_VERSION`, `RUNTIME_VERSION`, `LICENSE`, `README.md`, `api.json`, `tsl-api.json`, `favicon.svg`

## การตั้งค่า

| ตัวแปร | ค่าเริ่มต้น | คำอธิบาย |
|---|---|---|
| `TMG_PORT` | `8652` | พอร์ต HTTP ของเซิร์ฟเวอร์ TMG |
| `TMG_HOME` | `%USERPROFILE%\.tmg-studio` | ตำแหน่งเก็บข้อมูล TMG |

## การแยกชื่อโปรเจกต์

- **TMG** = ชุด Studio ที่รวมทุกอย่าง (editor, server, tools, runtimes, helper) ไว้ใน bundle เดียว
- **TMR** = native runtime เท่านั้น (TMR templates สำหรับ Export)
- **TME** = game engine
- **TSL** = ภาษาและ compiler

## repo ที่เกี่ยวข้อง

- [TMA-Linux](https://github.com/TM-Forge/TMA-Linux)
- [TMA-Windows](https://github.com/TM-Forge/TMA-Windows)
- [TMG-Runtime](https://github.com/TM-Forge/TMG-Runtime)

## สัญญาอนุญาต

GPL-3.0-or-later ดูรายละเอียดได้ที่ [LICENSE](LICENSE)
