# En la PC (Windows): baja del servidor el último backup y guarda una copia fuera del VPS.
#   .\traer_backup.ps1                              baja el último (pide la contraseña de SSH si no hay clave)
#   .\traer_backup.ps1 -Programar                   además lo deja programado todos los días a las 10:00
#                                                   (necesita entrar por SSH con clave, sin contraseña)
# El archivo tiene datos personales de menores: la carpeta de destino no se comparte ni se sube a git.
param(
    [string]$Servidor = "deploy@gestion.xn--mutualsueoamarillo-v0b.com",
    [int]$Puerto = 22,
    [string]$Remoto = "cef18/cef18-deploy/backups",
    [string]$Destino = (Join-Path $PSScriptRoot "..\backups\servidor"),
    [int]$Conservar = 30,
    [switch]$Programar,
    [switch]$SinPreguntar
)
$ErrorActionPreference = "Stop"
$opciones = @()
if ($SinPreguntar) { $opciones = @("-o", "BatchMode=yes") }

$linea = & ssh @opciones -p $Puerto $Servidor "cd $Remoto && f=`$(ls -1t cef18_*.sql.gz | head -1) && sha256sum `$f"
if ($LASTEXITCODE -ne 0 -or -not $linea) { throw "No se pudo consultar el último backup en $Servidor." }
$huella, $nombre = ([string]$linea).Trim() -split "\s+", 2
if ($nombre -notmatch '^cef18_[\d_-]+\.sql\.gz$') { throw "Nombre de backup inesperado: $nombre" }

New-Item -ItemType Directory -Force $Destino | Out-Null
$Destino = (Resolve-Path $Destino).Path
$final = Join-Path $Destino $nombre
if ((Test-Path $final) -and ((Get-FileHash $final -Algorithm SHA256).Hash -eq $huella)) {
    Write-Output "El último backup ya estaba copiado: $final"
} else {
    $parcial = "$final.parcial"
    & scp @opciones -P $Puerto "${Servidor}:$Remoto/$nombre" $parcial
    if ($LASTEXITCODE -ne 0) { throw "Falló la copia de $nombre." }
    if ((Get-FileHash $parcial -Algorithm SHA256).Hash -ne $huella) {
        Remove-Item $parcial
        throw "La copia de $nombre llegó dañada; volver a intentar."
    }
    Move-Item -Force $parcial $final
    Write-Output "Copia guardada: $final"
}
Get-ChildItem $Destino -Filter "cef18_*.sql.gz" | Sort-Object Name -Descending | Select-Object -Skip $Conservar | Remove-Item

if ($Programar) {
    $argumentos = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Servidor $Servidor -Puerto $Puerto " +
                  "-Remoto $Remoto -Destino `"$Destino`" -Conservar $Conservar -SinPreguntar"
    $accion = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argumentos
    $cuando = New-ScheduledTaskTrigger -Daily -At "10:00"
    $ajustes = New-ScheduledTaskSettingsSet -StartWhenAvailable   # si la PC estaba apagada, corre al prenderla
    Register-ScheduledTask -TaskName "CEF18 - copia del backup" -Action $accion -Trigger $cuando -Settings $ajustes -Force | Out-Null
    Write-Output "Copia diaria programada a las 10:00 (tarea «CEF18 - copia del backup»)."
}
