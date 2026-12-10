@echo off
setlocal DisableDelayedExpansion
set "OPENBLAS_NUM_THREADS=1"
set "OMP_NUM_THREADS=1"
set "RAYON_NUM_THREADS=1"
set "disc=%~1"
if not defined disc (
 echo Drag your USA SMB2 ISO, RVZ or GameCube CISO here and press Enter.
 set /p "disc=Disc image: "
)
set "disc=%disc:"=%"
echo Generating the full mod in background mode. This can take several minutes.
start "" /b /low /wait "%~dp0runtime\python.exe" -B "%~dp0import_smb2.py" "%disc%" "%~dp0MonkeyBall.zip"
set "status=%errorlevel%"
pause
exit /b %status%
