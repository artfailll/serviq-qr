# ServiQ - tek komutla yeni restoran kurulumu (Windows)
#
# PowerShell'e yapistirip Enter'a basin:
#   irm https://serviq.com.tr/kur.ps1 | iex
#
# Ne yapar: Node.js yoksa kurar, ServiQ'in guncel dosyalarini indirir (Git gerekmez),
# restoran bilgilerini sorar, isletmeyi olusturur, giris bilgilerini ve QR dosyalarini
# Masaustune koyar, Kasa ve Yonetim kisayollarini olusturur.
# Var olan bir isletmenin verilerine asla dokunmaz.

& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

  $Repo    = 'artfailll/serviq-qr'
  $Branch  = if ($env:SERVIQ_BRANCH) { $env:SERVIQ_BRANCH } else { 'main' }
  $Site    = 'https://serviq.com.tr'
  # Alan adi gecici olarak calismiyorsa kisayollar yedek adrese yonlendirilir (iki adres de ayni sistemdir).
  try {
    $probe = Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Uri "$Site/kur.ps1"
    if ($probe.Content -notmatch 'SERVIQ') { throw 'eski sunucu' }
  } catch { $Site = 'https://serviq-qr.pastacihani.workers.dev' }
  $Root    = Join-Path $env:USERPROFILE 'Serviq'
  $App     = Join-Path $Root 'serviq-qr'
  $LogFile = Join-Path $Root 'kurulum-gunlugu.txt'
  New-Item -ItemType Directory -Force -Path $Root | Out-Null

  function Log($text) { try { Add-Content -Path $LogFile -Value ('[' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '] ' + $text) -Encoding UTF8 } catch {} }

  function Say($text, $color = 'Gray') { Write-Host $text -ForegroundColor $color }
  function Step($n, $text) { Write-Host ''; Write-Host "[$n/5] $text" -ForegroundColor Cyan; Log "Adim $n - $text" }
  function Fail($text) { throw [System.Exception]::new($text) }
  function Ask($prompt, $default, $envName) {
    $preset = [Environment]::GetEnvironmentVariable($envName)
    if ($preset) { return $preset.Trim() }
    $suffix = if ($default) { " [$default]" } else { '' }
    $value = Read-Host "  $prompt$suffix"
    if ([string]::IsNullOrWhiteSpace($value)) { return $default }
    return $value.Trim()
  }
  function AskValid($prompt, $default, $envName, $pattern, $message) {
    while ($true) {
      $v = Ask $prompt $default $envName
      if ($v -match $pattern) { return $v }
      if ([Environment]::GetEnvironmentVariable($envName)) { Fail $message }
      Say "  $message" 'Yellow'
    }
  }
  function Slug($text) {
    # Turkce harfler (karakter koduyla; dosya kodlamasindan bagimsiz): c g i i o s u
    $map = @{ 0xE7='c'; 0xC7='c'; 0x11F='g'; 0x11E='g'; 0x131='i'; 0x130='i'; 0xF6='o'; 0xD6='o'; 0x15F='s'; 0x15E='s'; 0xFC='u'; 0xDC='u' }
    $s = ''
    foreach ($ch in $text.ToCharArray()) { $k = [int]$ch; if ($map.ContainsKey($k)) { $s += $map[$k] } else { $s += [string]$ch } }
    $s = $s.ToLowerInvariant() -replace '[^a-z0-9]+', '-'
    return $s.Trim('-')
  }
  function NewPin() {
    $bytes = New-Object byte[] 4
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    return ([BitConverter]::ToUInt32($bytes, 0) % 900000 + 100000).ToString()
  }
  function RefreshPath() {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
  }
  function NodeOk() {
    $n = Get-Command node -ErrorAction SilentlyContinue
    if (-not $n) { return $false }
    $v = (& node -v) -replace '^v', ''
    return ([int]($v.Split('.')[0]) -ge 18)
  }

  Write-Host ''
  Write-Host '  ==============================================' -ForegroundColor DarkCyan
  Write-Host '        SERVIQ  -  YENI RESTORAN KURULUMU' -ForegroundColor White
  Write-Host '  ==============================================' -ForegroundColor DarkCyan

  try {
    # 1) Node.js
    Step 1 'Node.js kontrol ediliyor'
    if (-not (NodeOk)) {
      $winget = Get-Command winget -ErrorAction SilentlyContinue
      if (-not $winget) { Fail "Node.js bulunamadi. https://nodejs.org adresinden LTS surumunu kurup bu komutu tekrar calistirin." }
      Say '  Node.js kuruluyor (bir kez, 1-2 dakika surebilir)...' 'Yellow'
      & winget install -e --id OpenJS.NodeJS.LTS --silent --accept-source-agreements --accept-package-agreements | Out-Null
      RefreshPath
      if (-not (NodeOk)) { Fail 'Node.js kuruldu ancak bu pencerede gorunmuyor. PowerShell penceresini kapatip komutu tekrar calistirin.' }
    }
    Say ("  Node.js " + (& node -v) + ' hazir.') 'Green'

    # 2) ServiQ dosyalari (Git gerekmez)
    Step 2 'ServiQ dosyalari indiriliyor'
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('serviq-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $zip = Join-Path $tmp 'serviq.zip'
    Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/$Repo/zip/$Branch" -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $src = Get-ChildItem $tmp -Directory | Select-Object -First 1
    if (-not $src) { Fail 'Indirilen paket acilamadi.' }
    New-Item -ItemType Directory -Force -Path $App | Out-Null
    # Kurulu restoran listesi, .env ve paketler korunur; diger dosyalar guncellenir.
    & robocopy $src.FullName $App /E /NFL /NDL /NJH /NJS /NP /XD node_modules kurulum-paketleri .git /XF .env | Out-Null
    if ($LASTEXITCODE -ge 8) { Fail 'Dosyalar kopyalanamadi.' }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Say '  Guncel dosyalar hazir.' 'Green'

    # 3) Gerekli araclar ve canli ayarlar
    Step 3 'Kurulum araclari hazirlaniyor'
    Push-Location $App
    try {
      $need = @()
      foreach ($pkg in @('dotenv', 'qrcode')) {
        $here = Join-Path $App "node_modules\$pkg"
        $up = Join-Path $Root "node_modules\$pkg"
        if (-not (Test-Path $here) -and -not (Test-Path $up)) {
          $ver = (& node -p "const p=require('./package.json');(p.dependencies||{})['$pkg']||(p.devDependencies||{})['$pkg']||'latest'").Trim()
          $need += "$pkg@$ver"
        }
      }
      if ($need.Count) {
        # Yalnizca gereken iki paket, uygulama klasorunun bir ustune kurulur (hizli, kucuk).
        if (-not (Test-Path (Join-Path $Root 'package.json'))) { Set-Content -Path (Join-Path $Root 'package.json') -Value '{"name":"serviq-kurulum","private":true}' -Encoding ASCII }
        & npm install --prefix $Root --no-audit --no-fund --loglevel=error @need | Out-Null
        if ($LASTEXITCODE -ne 0) { Fail 'Gerekli paketler indirilemedi. Internet baglantisini kontrol edin.' }
      }
      $envFile = Join-Path $App '.env'
      $envOk = (Test-Path $envFile) -and ((Get-Content $envFile -Raw) -match 'VITE_FIREBASE_DATABASE_URL=https://')
      if (-not $envOk) {
        & node scripts\bootstrap-firebase.cjs
        if ($LASTEXITCODE -ne 0) { Fail 'Canli ayarlar alinamadi. Internet baglantisini kontrol edin.' }
      }
      Say '  Araclar hazir.' 'Green'

      # Windows'un gercek Masaustu klasoru (OneDrive'a tasinmis olsa bile)
      $desktop = [Environment]::GetFolderPath('Desktop')
      if (-not $desktop -or -not (Test-Path $desktop)) { $desktop = Join-Path $env:USERPROFILE 'Desktop'; New-Item -ItemType Directory -Force -Path $desktop | Out-Null }

      # 4) Restoran bilgileri
      Step 4 'Restoran bilgileri'
      $name = AskValid 'Restoran adi' '' 'SERVIQ_BUSINESS_NAME' '\S' 'Restoran adi bos olamaz.'
      $id = ''
      while (-not $id) {
        $id = Slug (Ask 'Isletme kodu (adreste gorunur)' (Slug $name) 'SERVIQ_BUSINESS_ID')
        if (-not $id) { if ($env:SERVIQ_BUSINESS_ID) { Fail 'Isletme kodu gecersiz.' }; Say '  Isletme kodu bos olamaz.' 'Yellow'; continue }
        # Kod baska bir isletmede kullaniliyorsa sonuna sayi eklenir; var olan isletmeye asla dokunulmaz.
        $base = $id; $n = 2
        if (Test-Path 'scripts\isletme-var-mi.cjs') {
          while ((& node scripts\isletme-var-mi.cjs $id) -eq 'VAR') { $id = "$base-$n"; $n++ }
        }
        if ($id -ne $base) { Say "  '$base' kodu baska bir isletmede kullaniliyor; '$id' kullanilacak." 'Yellow' }
      }
      Log "Isletme kodu: $id"
      $tables = AskValid 'Masa sayisi' '10' 'SERVIQ_TABLE_COUNT' '^([1-9]|[1-9]\d|[1-4]\d\d|500)$' 'Masa sayisi 1-500 arasinda bir sayi olmali.'
      $color = AskValid 'Marka rengi (HEX, Enter = turuncu)' '#f97316' 'SERVIQ_BRAND_COLOR' '^#[0-9a-fA-F]{6}$' 'Renk #f97316 biciminde olmali.'

      $pin = $env:SERVIQ_ADMIN_PASSWORD
      if (-not $pin) {
        Say '  Yonetici sifresi: bos birakirsaniz 6 haneli guvenli bir sifre uretilir.' 'DarkGray'
        while ($true) {
          $first = Read-Host '  Yonetici sifresi'
          if ([string]::IsNullOrWhiteSpace($first)) { $pin = NewPin; break }
          if ($first.Trim().Length -lt 4) { Say '  Sifre en az 4 karakter olmali.' 'Yellow'; continue }
          $again = Read-Host '  Sifreyi tekrar yazin'
          if ($again.Trim() -ne $first.Trim()) { Say '  Sifreler ayni degil, tekrar deneyin.' 'Yellow'; continue }
          $pin = $first.Trim(); break
        }
      }

      # 5) Kurulum
      Step 5 'Isletme olusturuluyor'
      $env:SERVIQ_DESKTOP = $desktop
      # Node uyarilari (stderr) kurulumu yarida kesmesin; sonuc cikis koduna gore degerlendirilir.
      $ErrorActionPreference = 'Continue'
      $out = & node yeni-musteri.cjs $name $id $tables $color $pin 2>&1 | ForEach-Object { "$_" }
      $code = $LASTEXITCODE
      $ErrorActionPreference = 'Stop'
      $out | ForEach-Object { Write-Host "  $_" }
      $out | ForEach-Object { Log "  $_" }
      if ($code -ne 0) { Fail 'Isletme olusturulamadi. Yukaridaki mesaji kontrol edin.' }
    } finally { Pop-Location }

    # Masaustu kisayollari
    $safe = $name -replace '[/\\?%*:|"<>]', '_'
    $q = [Uri]::EscapeDataString($id)
    $kasaUrl = "$Site/kasa?isletme=$q"
    $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LocalAppData\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    $browser = if ($chrome) { $chrome } else { $edge }
    try {
      $shell = New-Object -ComObject WScript.Shell
      if ($browser) {
        $lnk = $shell.CreateShortcut((Join-Path $desktop "$safe - Kasa.lnk"))
        $lnk.TargetPath = $browser
        $lnk.Arguments = "--kiosk-printing --app=`"$kasaUrl`""
        $lnk.Description = 'ServiQ Kasa (fisler onay sormadan yazdirilir)'
        $lnk.Save()
      } else {
        Set-Content -Path (Join-Path $desktop "$safe - Kasa.url") -Value "[InternetShortcut]`r`nURL=$kasaUrl" -Encoding ASCII
      }
      Set-Content -Path (Join-Path $desktop "$safe - Yonetim.url") -Value "[InternetShortcut]`r`nURL=$Site/yonetim?isletme=$q" -Encoding ASCII
    } catch { Say '  Kisayollar olusturulamadi; adresler giris bilgileri dosyasinda.' 'Yellow' }

    Write-Host ''
    Write-Host '  ==============================================' -ForegroundColor Green
    Write-Host '              KURULUM TAMAMLANDI' -ForegroundColor Green
    Write-Host '  ==============================================' -ForegroundColor Green
    Write-Host ''
    Write-Host "  Restoran        : $name"
    Write-Host "  Isletme kodu    : $id"
    Write-Host "  Yonetici sifresi: $pin" -ForegroundColor Yellow
    Write-Host ''
    Log "Kurulum tamamlandi: $id"
    Write-Host "  Masaustune eklenenler ($desktop):"
    Write-Host "   - $name - GIRIS BILGILERI.txt  (sifre ve tum adresler)"
    Write-Host "   - $name - Kasa  (kasa ekranini acar, fis onaysiz yazdirilir)"
    Write-Host "   - $name - Yonetim  (menu, fiyat, masa ayarlari)"
    Write-Host ''
    Write-Host '  Kasa ve garson ekranlari bu cihazda 30 gun boyunca sifreyi hatirlar.' -ForegroundColor DarkGray
    $info = Join-Path $desktop "$safe - GIRIS BILGILERI.txt"
    if (Test-Path $info) { Start-Process notepad.exe -ArgumentList "`"$info`"" }
    $pkgDir = Get-ChildItem (Join-Path $App 'kurulum-paketleri') -Directory -Filter 'kurulum-*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($pkgDir -and -not $env:SERVIQ_NO_OPEN) { Start-Process explorer.exe -ArgumentList "`"$($pkgDir.FullName)`"" }
  } catch {
    Write-Host ''
    Write-Host ('  HATA: ' + $_.Exception.Message) -ForegroundColor Red
    Log ('HATA: ' + $_.Exception.Message)
    Write-Host "  Ayrintilar: $LogFile" -ForegroundColor DarkGray
    Write-Host '  Sorun devam ederse bu pencerenin ekran goruntusunu gonderin.' -ForegroundColor DarkGray
    $global:LASTEXITCODE = 1
  }
}
