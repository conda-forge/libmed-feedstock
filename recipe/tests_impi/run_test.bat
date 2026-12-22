@echo on
:: Parallel MED on 2 ranks (Intel MPI), through the C and the Fortran API.
setlocal
cd tests_impi
if errorlevel 1 exit 1

set "INCLUDE=%PREFIX%\opt\compiler\include\intel64;%PREFIX%\Library\include;%INCLUDE%"
set "LIB=%PREFIX%\Library\lib;%LIB%"
set "PATH=%PREFIX%\Library\bin;%PATH%"

%CC% /nologo /MD test_par.c /Fe:test_par_c.exe /link medC.lib impi.lib
if errorlevel 1 exit 1
mpiexec -n 2 test_par_c.exe
:: "neq 0", because "if errorlevel 1" misses negative exit codes
if %ERRORLEVEL% neq 0 exit 1

ifx /nologo /MD test_par.f90 /exe:test_par_f.exe /link medfwrap.lib med.lib impi.lib
if errorlevel 1 exit 1
mpiexec -n 2 test_par_f.exe
if %ERRORLEVEL% neq 0 exit 1
