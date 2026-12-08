@echo off
rem Runs all test programs on the pipelined CPU. Needs Icarus Verilog (iverilog, vvp) and Python 3 on PATH.
cd /d "%~dp0"
python run_tests.py %*
