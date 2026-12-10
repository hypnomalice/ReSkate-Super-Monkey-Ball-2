"""Read selected files from the user's GameCube ISO without extracting it all."""
from pathlib import Path
import struct

class Disc:
    def __init__(self,path):
        self.path=Path(path)
        with self.path.open('rb') as f:
            self.game_id=f.read(6).decode('ascii')
            f.seek(0x424);offset,size=struct.unpack('>II',f.read(8))
            if not 12<=size<=16*1024*1024 or offset+size>self.path.stat().st_size:
                raise ValueError('Invalid GameCube file table')
            f.seek(offset);table=f.read(size)
        count=struct.unpack_from('>I',table,8)[0];names=count*12
        if count<1 or names>len(table):
            raise ValueError('Invalid GameCube directory count')
        self.files={};stack=[('',count)]
        for i in range(1,count):
            while i>=stack[-1][1]:stack.pop()
            kind,offset,size=struct.unpack_from('>III',table,i*12)
            at=names+(kind&0xffffff)
            name=table[at:table.index(b'\0',at)].decode()
            if not name or name in ('.','..') or any(ch in name for ch in ('/',chr(92),':')):
                raise ValueError('Invalid GameCube filename')
            path=stack[-1][0]+name
            if kind>>24:
                if not i<size<=stack[-1][1]:raise ValueError('Invalid GameCube directory extent')
                stack.append((path+'/',size))
            else:
                if offset+size>self.path.stat().st_size or path in self.files:
                    raise ValueError('Invalid GameCube file extent')
                self.files[path]=(offset,size)
    def read(self,path):
        offset,size=self.files[path]
        with self.path.open('rb') as f:f.seek(offset);data=f.read(size)
        if len(data)!=size:raise ValueError('Truncated disc file: '+path)
        return data
