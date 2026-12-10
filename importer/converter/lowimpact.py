import os
for name in ('OPENBLAS_NUM_THREADS','OMP_NUM_THREADS','MKL_NUM_THREADS','RAYON_NUM_THREADS'):
    os.environ[name]='1'
if os.name=='nt':
    import ctypes
    kernel=ctypes.WinDLL('kernel32',use_last_error=True)
    kernel.GetCurrentProcess.restype=ctypes.c_void_p
    kernel.SetPriorityClass.argtypes=(ctypes.c_void_p,ctypes.c_uint32)
    if not kernel.SetPriorityClass(kernel.GetCurrentProcess(),0x00100000):
        raise OSError(ctypes.get_last_error(),'Could not enable background conversion mode')
