"""engine.py folder word...: engine.dll as Launcher.exe --engine runs it, for the build, which has no Launcher.exe yet"""
import ctypes, os, sys
os.add_dll_directory(os.path.abspath(sys.argv[1]))
words = [word.encode() for word in sys.argv[2:]]
sys.exit(ctypes.CDLL(os.path.abspath(os.path.join(sys.argv[1], 'engine.dll'))).engine(len(words), (ctypes.c_char_p * len(words))(*words)))
