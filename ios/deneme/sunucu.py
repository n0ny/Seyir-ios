# Sahte Xtream sunucusu (uydurma adlar, kendi çizdiğimiz afişler)
import select,socket,json,os,http.server,threading,time,urllib.parse as U
D=os.path.dirname(os.path.abspath(__file__)); B='http://127.0.0.1:8001'
T=['Kuzey Rüzgârı','Son Fener','Gece Treni','Yedi Tepe','Mavi Hat','Sessiz Liman','Kum Saati','Uzak Yıldız','Dağ Evi','Liman Sokağı','Dördüncü Kat','Rota']
BAYRAK=set(); SAY={}; GUNLUK=open('/tmp/sunucu.log','a',buffering=1)
def yaz(*a): GUNLUK.write(time.strftime('%H:%M:%S ')+' '.join(map(str,a))+'\n')
KANAL=[(101,'Kuzey TV','9','k1'),(102,'Deniz TV','9','k2'),(103,'Orman TV','9','k3'),(104,'Ses AC3','8','ac3'),(107,'Ses EAC3','8','eac3'),(108,'Ses MP2','8','mp2'),(109,'Ses Karisik','8','karisik'),(110,'Ses AAC','8','aac'),(157,'Parçalı Kanal','8','hls'),(158,'Ağır Kanal','8','agir'),(151,'Yasak Kanal','8','yasak'),(152,'Kapalı Kanal','8','kapali'),(153,'Boş Kanal','8','bos'),(154,'Arızalı Kanal','8','ariza'),(155,'Sağır Kanal','8','sagir'),(105,'Donan Kanal','8','donan'),(106,'Kopan Kanal','8','kopan'),(156,'Kopan İkinci','8','kopan2')]+[(110+i,f'Uzun Liste {i}',str(20+i%14),'k%d'%(1+i%3)) for i in range(1,41)]
TUR={k[0]:k[3] for k in KANAL}
M3U='#EXTM3U\n'+''.join(f'#EXTINF:-1 group-title="{g}",{n}\n{B}{y}\n' for g,n,y in [('Ulusal','Kuzey TV','/canli/k1.ts'),('Ulusal','Deniz TV','/canli/k2.ts'),('Deneme','Dash Kanal','/dash/yayin.mpd'),('Deneme','Bozuk Dash','/bozuk.mpd'),('Deneme','Ism Kanal','/yok.ism/Manifest'),('Deneme','Ses AC3','/canli/ac3.ts'),('Deneme','Orman TV','/canli/k3.ts')])
def canli(s,tur):
    """Gerçek zamanlı akış. donan: ilk bağlantıda 12 sn sonra veri kesilir ama bağlantı açık kalır; kopan: ilk bağlantı 12 sn sonra kapanır"""
    SAY[tur]=n=SAY.get(tur,0)+1; yaz('CANLI',tur,'bağlantı',n,s.headers.get('User-Agent'))
    if tur in ('yasak','kapali','ariza'):
        s.send_response({'yasak':403,'kapali':404,'ariza':503}[tur]); s.send_header('Content-Length','0'); s.end_headers(); return
    if tur=='bos': b=b'<html><body>offline</body></html>'; s.send_response(200); s.send_header('Content-Type','text/html'); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b); return
    if tur=='hls': b=hls('kanal'); s.send_response(200); s.send_header('Content-Type','application/vnd.apple.mpegurl'); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b); return
    if tur=='agir': time.sleep(9); tur='k2'  # geç cevap veren sunucu
    if tur=='sagir': time.sleep(60); return
    v=open(f'{D}/canli/'+{'donan':'k1','kopan':'k2','kopan2':'k3'}.get(tur,tur)+'.ts','rb').read(); sn=60 if tur in ('ac3','eac3','mp2','karisik','aac') else 200; hiz=len(v)//sn
    s.send_response(200); s.send_header('Content-Type','video/mp2t'); s.end_headers()
    t0=time.time(); i=0; on=6
    try:
        while i<len(v):
            gecen=time.time()-t0
            if n==1 and tur=='donan' and gecen>12: yaz('donan: veri kesildi'); time.sleep(90); return
            if n==1 and tur.startswith('kopan') and gecen>12: yaz('kopan: bağlantı kapatıldı'); return
            hedef=min(len(v),int((gecen+on)*hiz)//188*188)
            if hedef>i: s.wfile.write(v[i:hedef]); i=hedef
            time.sleep(.2)
    except Exception: pass
    finally: yaz('CANLI',tur,'bitti',int(time.time()-t0),'sn')
HLS=[l for l in open(D+'/canli/hls/l.m3u8').read().split('\n') if l.startswith('#EXTINF')]; BAS={}
def hls(ad):
    """Canlı HLS: 5 parçalık kayan pencere, 4 saniyede bir ilerler"""
    n=int((time.time()-BAS.setdefault(ad,time.time()))//4); son=min(n+5,len(HLS)); bas=max(0,son-5)
    return ('#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n#EXT-X-MEDIA-SEQUENCE:%d\n'%bas+''.join(f'{HLS[i]}\n{B}/parca/s{i:03d}.ts\n' for i in range(bas,son))).encode()
# TMDB'nin sahtesi: uydurma oyuncular, kendi çizdiğimiz portreler
OYUN=[('Deniz Korkut','Kaptan Rıza'),('Selin Aras','Nehir'),('Halil Ferah','Fenerci'),('Ece Tunalı','Dr. Mine'),('Ayla Sert','Zehra'),('Kaan Demirel','Tayfun')]
def tmdb(q):
    yaz('TMDB',q); ad=q.get('ad',''); dizi_=q.get('tur')=='tv'
    if ad not in ('Kuzey Rüzgârı','Yedi Tepe','Mavi Hat','Sessiz Liman','Rota') or not (q.get('yil') or q.get('id')): return dict(ok=True,eslesme=None,tmdb=None)
    return dict(ok=True,eslesme='arama' if q.get('yil') else 'kimlik',tmdb=42,baslik=ad,ozgun={'Kuzey Rüzgârı':'The North Wind','Rota':'The Route'}.get(ad,ad),yil=int(q.get('yil') or 2021),
      ozet='Karlı dağların ardındaki küçük bir kasabaya yerleşen eski bir kaptan, yıllar önce kaybolan kardeşinin izini ararken kasabanın sakladığı sırla yüzleşir.',
      puan=8.1,sure=0 if dizi_ else 102,turler=['Macera','Dram','Gizem','Aile'],yonetmen=['Leyla Aksu'],
      oyuncular=[dict(ad=a,rol=r,foto=f'{B}/afis/o{i+1}.jpg' if i!=4 else None) for i,(a,r) in enumerate(OYUN)],arka=f'{B}/afis/arka.jpg',afis=f'{B}/afis/1.jpg',fragman='abcdefghijk' if ad!='Mavi Hat' else None)
KESIK={}
def film(i): return dict(num=i,stream_id=i,name=T[i-1],category_id=str(1+i%2),stream_icon=f'{B}/afis/{i}.jpg',container_extension='mkv' if i in (1,3) else 'mp4',rating=str(6+i/4),year=str(2010+i),added=str(1766000000+i*1000))
def dizi(i): return dict(series_id=i,name=T[i-1],category_id='5',cover=f'{B}/afis/{i}.jpg',plot='Küçük bir sahil kasabasında geçen uydurma bir hikâye.',rating='7.8',releaseDate='2021-01-01',genre='Dram',last_modified='1766009999' if 'yeni' in BAYRAK and i==9 else str(1766000000+i))
def cevap(a,q):
    return {None:dict(user_info=dict(auth=1,status='Active',exp_date='1900000000',max_connections='2'),server_info={}),
     'get_live_categories':[dict(category_id='9',category_name='Ulusal'),dict(category_id='8',category_name='Deneme'),*[dict(category_id=str(20+i),category_name=n) for i,n in enumerate(['Haber','Belgesel','Çocuk','Spor','Müzik','Yerel','Radyo','Sinema','Yaşam','Ekonomi','Doğa','Tarih','Bilim','Yabancı'])]],
     'get_live_streams':[dict(num=j+1,stream_id=k[0],name=k[1],category_id=k[2],stream_icon='') for j,k in enumerate(KANAL)],
     'get_vod_categories':[dict(category_id='1',category_name='Dram'),dict(category_id='2',category_name='Macera')],
     'get_vod_streams':[film(i) for i in range(1,9)]+([dict(num=i,stream_id=i,name=f'Uzun Liste Filmi {i}',category_id=str(1+i%2),stream_icon=f'{B}/afis/{1+i%12}.jpg',container_extension='mp4',rating='6',year='2001',added=str(1700000000+i)) for i in range(1000,41000)] if 'buyuk' in BAYRAK else []),
     'get_series_categories':[dict(category_id='5',category_name='Yerli dizi')],
     'get_series':[dizi(i) for i in range(9,13)],
     'get_vod_info':dict(info=dict(plot='Bir gece yola çıkan üç arkadaşın uydurma hikâyesi.',genre='Dram',duration='01:42:00',director='—',backdrop_path=[f'{B}/afis/arka.jpg'] if int(q.get('vod_id') or 0)%2 else [])),
     'get_series_info':dict(info=dict(plot='Küçük bir sahil kasabasında geçen uydurma bir hikâye.',genre='Dram'),episodes={'1':[dict(id=900+n,episode_num=n,season=1,title=f'Bölüm {n}',container_extension='mp4',info=dict(duration='00:45:00')) for n in range(1,7 if 'yeni' in BAYRAK else 6)]}),
    }.get(a,[])
class H(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def do_GET(s):
        u=U.urlparse(s.path); q=dict(U.parse_qsl(u.query))
        if u.path.endswith('player_api.php'): b=json.dumps(cevap(q.get('action'),q)).encode(); t='application/json'
        elif u.path.startswith('/live/'): s.close_connection=True; return canli(s,TUR.get(int(os.path.basename(u.path).split('.')[0]),'k1'))
        elif u.path.startswith('/canli/'): s.close_connection=True; return canli(s,os.path.basename(u.path)[:-3])
        elif u.path.startswith('/gizli/'):  # uzantısız adreste HLS
            yaz('HLS listesi',u.path); b=hls(u.path); t='application/vnd.apple.mpegurl'
        elif u.path=='/tmdb.php': b=json.dumps(tmdb(q)).encode(); t='application/json'
        elif u.path=='/epg.xml':
            f=lambda d: time.strftime('%Y%m%d%H%M%S +0000',time.gmtime(time.time()+d*60))
            b=('<?xml version="1.0" encoding="UTF-8"?><tv>'+''.join(f'<channel id="{k}"><display-name>{k}</display-name></channel>' for k in ('e1','e2'))+''.join(f'<programme start="{f(-40)}" stop="{f(200)}" channel="{k}"><title>{t}</title></programme>' for k,t in (('e1','Sabahın İlk Işıkları Belgeseli'),('e2','Haber')))+'</tv>').encode(); t='application/xml'
        elif u.path.startswith('/parca/'): b=open(f'{D}/canli/hls/'+os.path.basename(u.path),'rb').read(); t='video/mp2t'
        elif u.path.startswith('/duz/'): yaz('düz',u.path); s.close_connection=True; return canli(s,'k2')  # uzantısız adreste düz yayın
        elif u.path.startswith(('/ilk403/','/ilkkopuk/')):
            SAY[u.path]=n=SAY.get(u.path,0)+1; yaz(u.path,'istek',n); s.close_connection=True
            if n%2==1:
                if 'kopuk' in u.path: s.connection.shutdown(2); return
                s.send_response(403); s.send_header('Content-Length','0'); s.end_headers(); return
            return canli(s,'k3')
        elif u.path.startswith('/bos/'): yaz('boş sayfa',u.path); b=b'<html><body>offline</body></html>'; t='text/html'
        elif u.path.startswith('/olu/'): yaz('ölü',u.path); s.send_response(404); s.send_header('Content-Length','0'); s.end_headers(); return
        elif u.path=='/liste.m3u': yaz('liste.m3u'); b=M3U.encode(); t='audio/x-mpegurl'
        elif u.path=='/hata.m3u': yaz('hata.m3u'); s.send_response(503); s.send_header('Content-Length','0'); s.end_headers(); return
        elif u.path=='/bozuk.mpd': yaz('bozuk.mpd'); b=b'<html>yok</html>'; t='text/html'
        elif u.path.startswith('/dash/'): yaz(u.path); b=open(f'{D}/canli/dash/'+os.path.basename(u.path),'rb').read(); t='application/dash+xml' if u.path.endswith('.mpd') else 'video/mp4'
        elif u.path.startswith('/bayrak/'): BAYRAK.add(os.path.basename(u.path)); b=b'ok'; t='text/plain'
        elif u.path.endswith(('.mp4','.mkv')):
            yaz('DOSYA',u.path,s.headers.get('Range'),s.headers.get('User-Agent'))
            ad=os.path.basename(u.path)
            if ad=='7.mp4' and not KESIK.get(ad):
                # Donan film: 20 saniyelik veriden sonra bağlantı açık kalır ama veri gelmez
                v=open(D+'/film-ses.mp4','rb').read(); r=s.headers.get('Range'); a0=int(r.split('=')[1].split('-')[0]) if r else 0; bas=v.find(b'mdat'); sinir=bas+(len(v)-bas)*30//180
                if a0<sinir:
                    s.send_response(206 if r else 200); s.send_header('Content-Type','video/mp4'); s.send_header('Accept-Ranges','bytes'); s.send_header('Content-Length',str(len(v)-a0))
                    if r: s.send_header('Content-Range',f'bytes {a0}-{len(v)-1}/{len(v)}')
                    s.end_headers(); s.close_connection=True; t0=time.time()
                    try:
                        s.wfile.write(v[a0:sinir]); s.wfile.flush()
                        while time.time()-t0<120:
                            if select.select([s.connection],[],[],.5)[0] and not s.connection.recv(1,socket.MSG_PEEK): break
                            if time.time()-t0>25: KESIK[ad]=1
                    except Exception as e: yaz(ad,'hata',e)
                    yaz(ad,'donuk bağlantı bitti',int(time.time()-t0),'sn'); return
            if ad in ('6.mp4','8.mp4'):
                # Yarıda kesilen film: 20 saniyelik veriden sonra bağlantı kopar. 6: on saniye sonra düzelir, 8: bir daha açılmaz
                v=open(D+'/film.mp4','rb').read(); r=s.headers.get('Range'); a0=int(r.split('=')[1].split('-')[0]) if r else 0; sinir=32446+(len(v)-32446)*20//600; k=KESIK.get(ad)
                if k and (ad=='8.mp4' or time.time()-k<10):
                    yaz(ad,'kapalı'); s.close_connection=True
                    if ad=='8.mp4': s.send_response(403); s.send_header('Content-Length','0'); s.end_headers()
                    else: s.connection.shutdown(2)
                    return
                if not k and a0<sinir:
                    s.send_response(206 if r else 200); s.send_header('Content-Type','video/mp4'); s.send_header('Accept-Ranges','bytes'); s.send_header('Content-Length',str(len(v)-a0))
                    if r: s.send_header('Content-Range',f'bytes {a0}-{len(v)-1}/{len(v)}')
                    s.end_headers(); s.close_connection=True
                    try: s.wfile.write(v[a0:sinir]); s.wfile.flush(); time.sleep(12); yaz(ad,'kesildi')
                    except Exception as e: yaz(ad,'istemci kapattı',e); return
                    KESIK[ad]=time.time(); s.connection.shutdown(2); return
            v=open(D+('/film-alt.mkv' if u.path.endswith('.mkv') else '/film-ses.mp4' if ad=='7.mp4' else '/film.mp4'),'rb').read(); r=s.headers.get('Range'); a0=int(r.split('=')[1].split('-')[0]) if r else 0; b=v[a0:]
            if a0>=len(v): s.send_response(416); s.send_header('Content-Range',f'bytes */{len(v)}'); s.send_header('Content-Length','0'); s.end_headers(); return
            s.send_response(206 if r else 200); s.send_header('Content-Type','video/mp4'); s.send_header('Accept-Ranges','bytes'); s.send_header('Content-Length',str(len(b)))
            if r: s.send_header('Content-Range',f'bytes {a0}-{len(v)-1}/{len(v)}')
            s.end_headers()
            try: s.wfile.write(b)
            except Exception: pass
            return
        elif u.path.startswith('/afis/'): b=open(D+'/afis/'+os.path.basename(u.path),'rb').read(); t='image/jpeg'
        else: s.send_response(404); s.end_headers(); return
        s.send_response(200); s.send_header('Content-Type',t); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
http.server.ThreadingHTTPServer(('0.0.0.0',8001),H).serve_forever()
