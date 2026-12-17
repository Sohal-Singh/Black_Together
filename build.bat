@echo off
pyinstaller --onefile --name helper --distpath . --workpath build --specpath build helper.py
pyinstaller --onefile --name launch --distpath . --workpath build --specpath build launch.py