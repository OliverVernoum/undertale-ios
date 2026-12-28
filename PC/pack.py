"""What goes into Launcher.exe and what a copy of it can carry.
pack.py parts out.zip folder...              the folders' files in one zip, for Start.cs
pack.py carry Launcher.exe new.exe name=path...   a personal copy with files at its end, added at its first start (Program.Carried). Never publish one with files of a game"""
import os, shutil, sys, zipfile

def add(zip, path, name):
    for folder, _, files in os.walk(path) if os.path.isdir(path) else [(None, None, None)]:
        if folder is None: zip.write(path, name)
        else:
            for file in sorted(files):
                full = os.path.join(folder, file)
                zip.write(full, '/'.join(filter(None, [name, os.path.relpath(full, path).replace(os.sep, '/')])))

if sys.argv[1] == 'parts':
    with zipfile.ZipFile(sys.argv[2], 'w', zipfile.ZIP_DEFLATED) as zip:
        for path in sys.argv[3:]: add(zip, path, '')
else:
    shutil.copyfile(sys.argv[2], sys.argv[3])
    with open(sys.argv[3], 'r+b') as program:
        program.seek(0, 2) # not mode 'a', which would take the zip inside the program for the one to go on with
        with zipfile.ZipFile(program, 'w', zipfile.ZIP_DEFLATED) as zip:
            for one in sys.argv[4:]: add(zip, *reversed(one.split('=', 1)))
