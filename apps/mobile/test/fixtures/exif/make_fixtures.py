# 견본 사진 정보 파일 만들기 (pillow + pillow-heif): python make_fixtures.py gps.jpg / gps.heic / gps.png / gps.webp
import sys
from PIL import Image
from PIL.PngImagePlugin import PngInfo
out=sys.argv[1]
if out.endswith('.heic'):
    import pillow_heif
    pillow_heif.register_heif_opener()
im=Image.new('RGB',(32,24),(200,120,90))
ex=Image.Exif()
ex[0x0112]=6  # orientation
ex[0x010F]='TestMaker'
gps={1:'N',2:(37.0,33.0,12.5),3:'E',4:(126.0,58.0,40.25),5:0,6:38.5}
ex[0x8825]=gps
ex.get_ifd(0x8769)[0x9003]='2025:04:05 06:07:08'
xmp=b'<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description xmlns:exif="http://ns.adobe.com/exif/1.0/" exif:GPSLatitude="37,33.208N" exif:GPSLongitude="126,58.67E"><exif:GPSAltitude>385/10</exif:GPSAltitude></rdf:Description></rdf:RDF></x:xmpmeta>'
if out.endswith('.png'):
    info=PngInfo()
    info.add_itxt('XML:com.adobe.xmp',xmp.decode())
    im.save(out,'PNG',exif=ex.tobytes(),pnginfo=info)
else:
    fmt={'heic':'HEIF','webp':'WEBP'}.get(out.rsplit('.',1)[1],'JPEG')
    im.save(out,fmt,exif=ex.tobytes(),xmp=xmp,quality=90)
