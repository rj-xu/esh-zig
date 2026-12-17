$connection = Get-NetTCPConnection -LocalPort 1234 -State Listen -ErrorAction SilentlyContinue
if ($connection) {
    Stop-Process -Id $connection.OwningProcess -Force -Confirm:$false
}
