#!/usr/bin/env bash
# Hafiz Control Panel - installer untuk Ubuntu/Debian
# Pakai: sudo bash install.sh [jaringan, mis. 192.168.1.0/24] [nama_user]
set -e
[ "$EUID" -eq 0 ] || { echo "Jalankan dengan: sudo bash install.sh"; exit 1; }

DIR=/var/www/html/dashboard
DATA=/var/lib/hafiz-dashboard
DEV=$(ip route show default | awk '{print $5; exit}')
NET=${1:-$(ip -4 route show dev "$DEV" scope link | awk '/src/{print $1; exit}')}
USR=${2:-hafiz}
[ -n "$NET" ] || { echo "Jaringan tidak terdeteksi. Isi manual: sudo bash install.sh 192.168.1.0/24"; exit 1; }
echo "Jaringan yang diizinkan: $NET"

apt-get update -y
apt-get install -y apache2 php libapache2-mod-php apache2-utils avahi-daemon

mkdir -p "$DIR/api"
install -d -o www-data -g www-data -m 750 "$DATA"

# ---------- API: statistik laptop ----------
cat > "$DIR/api/stats.php" <<'EOF'
<?php
header('Content-Type: application/json');
header('Cache-Control: no-store');
function cpu(){ $p=preg_split('/\s+/',trim(file('/proc/stat')[0])); array_shift($p); return [array_sum($p), $p[3]+$p[4]]; }
[$t1,$i1]=cpu(); usleep(250000); [$t2,$i2]=cpu();
$cpu = $t2>$t1 ? round(100*(1-($i2-$i1)/($t2-$t1)),1) : 0;
$m=[]; foreach(file('/proc/meminfo') as $l){ if(preg_match('/^(\w+):\s+(\d+)/',$l,$x)) $m[$x[1]]=$x[2]*1024; }
$dt=disk_total_space('/'); $df=disk_free_space('/');
echo json_encode([
  'cpu'=>$cpu,
  'ram'=>['used'=>$m['MemTotal']-$m['MemAvailable'],'total'=>$m['MemTotal']],
  'disk'=>['used'=>$dt-$df,'total'=>$dt],
  'uptime'=>(int)explode(' ',file_get_contents('/proc/uptime'))[0]
]);
EOF

# ---------- API: simpan & baca data (to-do, catatan, tautan, jadwal) ----------
cat > "$DIR/api/data.php" <<'EOF'
<?php
header('Content-Type: application/json');
header('Cache-Control: no-store');
$dir='/var/lib/hafiz-dashboard';
$k=$_GET['k']??'';
if(!in_array($k,['todo','notes','links','jadwal'],true)){ http_response_code(400); exit('{"error":"kunci tidak valid"}'); }
$f="$dir/$k.json";
if($_SERVER['REQUEST_METHOD']==='POST'){
  if(($_SERVER['HTTP_X_REQ']??'')!=='1'){ http_response_code(403); exit('{"error":"ditolak"}'); }
  $b=file_get_contents('php://input');
  if(strlen($b)>100000 || json_decode($b)===null){ http_response_code(400); exit('{"error":"data tidak valid"}'); }
  file_put_contents($f,$b,LOCK_EX);
  exit('{"ok":1}');
}
echo is_file($f) ? file_get_contents($f) : 'null';
EOF

# ---------- Halaman dashboard ----------
cat > "$DIR/index.html" <<'EOF'
<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Hafiz Control Panel</title>
<link href="https://fonts.googleapis.com/css2?family=Space+Grotesk:wght@500;700&family=Space+Mono:wght@700&display=swap" rel="stylesheet">
<style>
:root{--bg:#fff1cc;--ink:#000;--y:#ffd93d;--p:#ff7ab8;--g:#8df05c;--b:#7cc7ff;--o:#ffa04d;--sh:6px 6px 0 var(--ink)}
*{box-sizing:border-box}
body{margin:0;padding:16px;background:var(--bg);color:var(--ink);font:500 16px/1.4 'Space Grotesk',system-ui,sans-serif;background-image:radial-gradient(#0003 1.5px,transparent 1.5px);background-size:22px 22px}
.grid{display:grid;grid-template-columns:repeat(12,1fr);gap:20px;max-width:1180px;margin:0 auto}
.card{grid-column:span 12;background:#fff;border:3px solid var(--ink);border-radius:16px;box-shadow:var(--sh);padding:18px}
@media(min-width:800px){.s4{grid-column:span 4}.s8{grid-column:span 8}}
h1{margin:0;font-size:clamp(28px,6vw,52px);line-height:1.05;letter-spacing:-.02em}
h2{display:inline-block;margin:0 0 14px;padding:3px 12px;font-size:18px;background:var(--ink);color:#fff;border-radius:8px;transform:rotate(-1.5deg)}
.mono{font-family:'Space Mono',monospace;font-weight:700}
.head{background:var(--y);display:flex;flex-wrap:wrap;justify-content:space-between;align-items:end;gap:12px}
#clock{font-size:clamp(32px,7vw,56px);line-height:1}
button{font:700 15px 'Space Grotesk',sans-serif;color:var(--ink);background:var(--g);border:3px solid var(--ink);border-radius:10px;padding:8px 14px;box-shadow:3px 3px 0 var(--ink);cursor:pointer;transition:transform .08s,box-shadow .08s}
button:active,.link:hover{transform:translate(3px,3px);box-shadow:0 0 0 var(--ink)}
button:focus-visible,input:focus-visible,textarea:focus-visible,.link:focus-visible{outline:4px solid var(--p);outline-offset:2px}
input,textarea{font:inherit;width:100%;padding:8px 10px;background:#fff;border:3px solid var(--ink);border-radius:10px}
input[type=checkbox]{width:24px;height:24px;flex:none;accent-color:var(--ink)}
textarea{min-height:150px;resize:vertical}
.row{display:flex;justify-content:space-between;gap:8px;margin:12px 0 4px}
.bar{height:24px;background:#fff;border:3px solid var(--ink);border-radius:8px;overflow:hidden}
.bar i{display:block;height:100%;width:0;background:var(--c);border-right:3px solid var(--ink);transition:width .5s}
#links{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:12px;margin-bottom:12px}
.link{display:flex;justify-content:space-between;align-items:center;gap:6px;padding:12px;color:var(--ink);text-decoration:none;font-weight:700;border:3px solid var(--ink);border-radius:12px;box-shadow:4px 4px 0 var(--ink);transition:transform .08s,box-shadow .08s}
.link button{padding:0 6px;box-shadow:none;background:#fff;font-size:13px}
ul{list-style:none;margin:0 0 12px;padding:0}
.item{display:flex;align-items:center;gap:10px;padding:8px 0;border-bottom:3px dashed #0003}
.item span{flex:1;overflow-wrap:anywhere}
.item.now{background:var(--y);margin:0 -8px;padding:8px;border:3px solid var(--ink);border-radius:10px}
.x{padding:0 8px;background:var(--p);box-shadow:2px 2px 0 var(--ink)}
form{display:flex;flex-wrap:wrap;gap:8px}
form input{flex:1 1 110px;width:auto}
.hint{margin:6px 0 0;font-size:14px}
</style>
</head>
<body>
<main class="grid">
  <header class="card head">
    <div><h1>Halo, Raden Hafiz!</h1><div id="date"></div></div>
    <div id="clock" class="mono"></div>
  </header>

  <section class="card s8" style="background:var(--b)">
    <h2>Kondisi laptop</h2>
    <div class="row"><b>CPU</b><span id="cpu-t" class="mono"></span></div><div class="bar"><i id="cpu-b" style="--c:var(--p)"></i></div>
    <div class="row"><b>Memori (RAM)</b><span id="ram-t" class="mono"></span></div><div class="bar"><i id="ram-b" style="--c:var(--y)"></i></div>
    <div class="row"><b>Penyimpanan</b><span id="disk-t" class="mono"></span></div><div class="bar"><i id="disk-b" style="--c:var(--g)"></i></div>
    <div class="row"><b>Menyala sejak</b><span id="up" class="mono"></span></div>
  </section>

  <section class="card s4" style="background:var(--o)">
    <h2>Cuaca</h2>
    <div id="temp" class="mono" style="font-size:48px;line-height:1">--</div>
    <div id="wdesc"></div>
    <ul id="wdays" style="margin-top:12px"></ul>
  </section>

  <section class="card">
    <h2>Tautan cepat</h2>
    <div id="links"></div>
    <form id="link-f"><input id="link-n" placeholder="Nama tautan" required maxlength="30"><input id="link-u" placeholder="/phpmyadmin atau https://..." required><button>Tambah tautan</button></form>
  </section>

  <section class="card s4" style="background:var(--g)">
    <h2>To-do</h2>
    <ul id="todo"></ul>
    <form id="todo-f"><input id="todo-i" placeholder="Tugas baru" required maxlength="120"><button style="background:var(--y)">Tambah</button></form>
  </section>

  <section class="card s4" style="background:var(--y)">
    <h2>Jadwal hari ini</h2>
    <ul id="jad"></ul>
    <form id="jad-f"><input id="jad-w" type="time" required style="flex:0 0 120px"><input id="jad-t" placeholder="Kegiatan" required maxlength="80"><button style="background:var(--p)">Tambah</button></form>
  </section>

  <section class="card s4" style="background:var(--p)">
    <h2>Catatan</h2>
    <textarea id="notes" placeholder="Tulis apa saja di sini"></textarea>
    <p id="ns" class="hint"></p>
  </section>
</main>

<script>
const $=s=>document.querySelector(s);
const api=async k=>{try{return await (await fetch('api/data.php?k='+k)).json()}catch{return null}};
const put=(k,v)=>fetch('api/data.php?k='+k,{method:'POST',headers:{'X-Req':'1'},body:JSON.stringify(v)});
const el=(t,c,x)=>{const e=document.createElement(t);if(c)e.className=c;if(x!=null)e.textContent=x;return e};
const gb=b=>(b/2**30).toFixed(1)+' GB';
const COL=['var(--y)','var(--p)','var(--g)','var(--b)','var(--o)'];
const DEF=[{n:'phpMyAdmin',u:'/phpmyadmin'},{n:'Dokumentasi Apache',u:'/manual'},{n:'Beranda server',u:'/'}];
let todo=[],links=[],jadwal=[];

/* jam */
function tick(){const d=new Date();$('#clock').textContent=d.toLocaleTimeString('id-ID',{hour12:false});$('#date').textContent=d.toLocaleDateString('id-ID',{weekday:'long',day:'numeric',month:'long',year:'numeric'})}
setInterval(tick,1000);tick();

/* statistik */
function bar(id,pct,txt){$('#'+id+'-b').style.width=Math.min(100,pct)+'%';$('#'+id+'-t').textContent=txt}
async function stats(){try{const s=await (await fetch('api/stats.php')).json();
bar('cpu',s.cpu,s.cpu+'%');
bar('ram',s.ram.used/s.ram.total*100,gb(s.ram.used)+' / '+gb(s.ram.total));
bar('disk',s.disk.used/s.disk.total*100,gb(s.disk.used)+' / '+gb(s.disk.total));
$('#up').textContent=Math.floor(s.uptime/3600)+' jam '+Math.floor(s.uptime%3600/60)+' menit'}catch{}}
setInterval(stats,2500);stats();

/* cuaca (Jakarta, ubah koordinat jika perlu) */
const WC={0:'Cerah',1:'Cerah berawan',2:'Berawan',3:'Mendung',45:'Berkabut',51:'Gerimis',61:'Hujan ringan',63:'Hujan',65:'Hujan lebat',80:'Hujan lokal',95:'Badai petir'};
async function weather(){try{const r=await (await fetch('https://api.open-meteo.com/v1/forecast?latitude=-6.2&longitude=106.85&current=temperature_2m,weather_code&daily=temperature_2m_max,precipitation_probability_max&timezone=auto&forecast_days=3')).json();
$('#temp').textContent=Math.round(r.current.temperature_2m)+'°C';
$('#wdesc').textContent=WC[r.current.weather_code]||'Kode cuaca '+r.current.weather_code;
const u=$('#wdays');u.replaceChildren();
r.daily.time.forEach((d,i)=>{const li=el('li','item');li.append(el('b','',new Date(d).toLocaleDateString('id-ID',{weekday:'short'})),el('span','',r.daily.temperature_2m_max[i]+'°C, hujan '+r.daily.precipitation_probability_max[i]+'%'));u.append(li)})
}catch{$('#wdesc').textContent='Cuaca butuh koneksi internet'}}

/* tautan */
function rLinks(){const box=$('#links');box.replaceChildren();links.forEach((l,i)=>{const a=el('a','link');a.href=l.u;a.style.background=COL[i%5];a.append(el('span','',l.n));const x=el('button','',''); x.textContent='✕';x.title='Hapus tautan';x.onclick=e=>{e.preventDefault();links.splice(i,1);put('links',links);rLinks()};a.append(x);box.append(a)})}
$('#link-f').onsubmit=e=>{e.preventDefault();const u=$('#link-u').value.trim();if(!/^(https?:\/\/|\/)/.test(u)){alert('Alamat harus diawali / atau http(s)://');return}links.push({n:$('#link-n').value.trim(),u});put('links',links);e.target.reset();rLinks()};

/* to-do */
function rTodo(){const ul=$('#todo');ul.replaceChildren();todo.forEach((it,i)=>{const li=el('li','item');const c=el('input');c.type='checkbox';c.checked=it.d;c.onchange=()=>{it.d=c.checked;put('todo',todo);rTodo()};const s=el('span','',it.t);if(it.d)s.style.textDecoration='line-through';const x=el('button','x','✕');x.title='Hapus tugas';x.onclick=()=>{todo.splice(i,1);put('todo',todo);rTodo()};li.append(c,s,x);ul.append(li)})}
$('#todo-f').onsubmit=e=>{e.preventDefault();todo.push({t:$('#todo-i').value.trim(),d:false});put('todo',todo);e.target.reset();rTodo()};

/* jadwal */
function rJad(){const ul=$('#jad');ul.replaceChildren();jadwal.sort((a,b)=>a.w.localeCompare(b.w));const n=new Date().toTimeString().slice(0,5);const cur=jadwal.filter(j=>j.w<=n).length-1;
jadwal.forEach((j,i)=>{const li=el('li','item'+(i===cur?' now':''));const x=el('button','x','✕');x.title='Hapus kegiatan';x.onclick=()=>{jadwal.splice(i,1);put('jadwal',jadwal);rJad()};li.append(el('b','mono',j.w),el('span','',j.t),x);ul.append(li)})}
$('#jad-f').onsubmit=e=>{e.preventDefault();jadwal.push({w:$('#jad-w').value,t:$('#jad-t').value.trim()});put('jadwal',jadwal);e.target.reset();rJad()};
setInterval(rJad,60000);

/* catatan */
let nt;$('#notes').oninput=()=>{$('#ns').textContent='Menyimpan...';clearTimeout(nt);nt=setTimeout(async()=>{await put('notes',{t:$('#notes').value});$('#ns').textContent='Tersimpan'},600)};

(async()=>{
todo=await api('todo')||[];links=await api('links')||DEF;jadwal=await api('jadwal')||[];
$('#notes').value=(await api('notes')||{t:''}).t||'';
rTodo();rLinks();rJad();weather();
})();
</script>
</body>
</html>
EOF

# ---------- Konfigurasi Apache: batas IP + password ----------
cat > /etc/apache2/conf-available/hafiz-dashboard.conf <<EOF
<Directory $DIR>
    Options -Indexes
    AllowOverride None
    AuthType Basic
    AuthName "Hafiz Control Panel"
    AuthUserFile /etc/apache2/.htpasswd-dashboard
    <RequireAll>
        Require ip 127.0.0.1 ::1 $NET
        Require valid-user
    </RequireAll>
</Directory>
EOF

echo "Buat password untuk user '$USR':"
htpasswd -c /etc/apache2/.htpasswd-dashboard "$USR"
chown root:www-data /etc/apache2/.htpasswd-dashboard
chmod 640 /etc/apache2/.htpasswd-dashboard

chown -R root:www-data "$DIR"
chmod -R 750 "$DIR"

a2enconf hafiz-dashboard
apache2ctl configtest
systemctl enable apache2
systemctl restart apache2

# Firewall: hanya tambah aturan, tidak mengaktifkan UFW otomatis
if command -v ufw >/dev/null; then
  ufw allow from "$NET" to any port 80 proto tcp || true
  echo "Aturan UFW ditambahkan. Aktifkan sendiri jika perlu: sudo ufw enable (pastikan SSH tidak terkunci)"
fi

IP=$(hostname -I | awk '{print $1}')
echo
echo "Selesai! Buka dari laptop atau HP (WiFi yang sama):"
echo "  http://$IP/dashboard/"
echo "  http://$(hostname).local/dashboard/"
