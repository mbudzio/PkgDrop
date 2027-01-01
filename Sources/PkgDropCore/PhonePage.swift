import Foundation

enum PhonePage {
    static func html(signedIn: Bool) -> String {
        let words: [String: String] = [
            "online": tr("połączona", "connected"), "offline": tr("nie odpowiada", "not responding"), "none": tr("Brak konsoli", "No console"),
            "gone": tr("Mac nie odpowiada. Sprawdź, czy PkgDrop jest otwarty.", "The Mac isn't responding. Check that PkgDrop is open."),
            "upload": tr("Przesyłam na Maca: ", "Uploading to the Mac: "), "broken": tr("Przesyłanie przerwane. Spróbuj ponownie.", "Upload interrupted. Try again."),
            "pause": tr("Wstrzymaj", "Pause"), "resume": tr("Wznów", "Resume"), "retry": tr("Spróbuj ponownie", "Try again"),
            "anyway": tr("Wyślij mimo to", "Send anyway"), "remove": tr("Usuń", "Remove"), "cancel": tr("Anuluj", "Cancel"),
            "sure": tr("Przerwać wysyłanie tego pliku?", "Stop sending this file?"), "notpkg": tr("To nie jest plik .pkg.", "This isn't a .pkg file."),
        ]
        let w = String(decoding: (try? JSONSerialization.data(withJSONObject: words)) ?? Data("{}".utf8), as: UTF8.self)
        let login = """
        <form id="login"><label for="pin">\(tr("PIN z okna PkgDrop na Macu", "PIN from the PkgDrop window on your Mac"))</label>
        <input id="pin" inputmode="numeric" autocomplete="one-time-code" maxlength="7" required><button class="main">\(tr("Połącz telefon", "Connect phone"))</button></form>
        """
        let app = """
        <p id="status"><i></i><span></span></p>
        <button class="main" id="pick">\(tr("Wybierz plik z telefonu", "Choose a file from the phone"))</button><input type="file" id="file" multiple hidden>
        <p id="up" hidden></p>
        <form id="link"><label for="url">\(tr("Link do pliku PKG", "Link to a PKG file"))</label><input id="url" type="url" placeholder="https://" autocomplete="off"><button>\(tr("Wyślij link na PS4", "Send link to the PS4"))</button></form>
        <section id="box" hidden><h2>\(tr("Kolejka", "Queue"))</h2><ul id="list"></ul></section>
        <footer>\(tr("Plik z telefonu trafia najpierw na Maca, a dopiero potem na PS4. Nie zamykaj strony, dopóki się nie prześle.", "A file from the phone goes to the Mac first, then to the PS4. Keep this page open until it has uploaded."))</footer>
        """
        return """
        <!doctype html><html lang="\(tr("pl", "en"))"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>PkgDrop</title><style>\(css)</style></head>
        <body><main><h1>PkgDrop</h1><p id="msg" role="alert" hidden></p>\(signedIn ? app : login)</main><script>const W=\(w.replacingOccurrences(of: "</", with: "<\\/"));\(js)</script></body></html>
        """
    }

    static let css = """
    :root{color-scheme:light dark;--bg:#fff;--ink:#10233f;--mute:#4a5d78;--line:#d3dde8;--field:#8a9bb0;--act:#1545c0;--on:#fff;--soft:#e4ecfb;--ok:#0b6b44;--bad:#a8231c;--slot:#10233f}
    @media(prefers-color-scheme:dark){:root{--bg:#121c2b;--ink:#e9f0f8;--mute:#a5b6cc;--line:#2c3d56;--field:#6d829f;--act:#8fb4ff;--on:#0d1c33;--soft:#1d2f4b;--ok:#7bdcae;--bad:#ffaba4;--slot:#070d16}}
    *{box-sizing:border-box}[hidden]{display:none!important}body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.45 -apple-system,system-ui,sans-serif}
    main{max-width:520px;margin:0 auto;padding:32px 20px}h1{margin:0;font-size:28px;letter-spacing:-.02em}h2{margin:32px 0 8px;font-size:20px}
    button,input{font:inherit;color:inherit;border-radius:12px}button{min-height:48px;padding:0 16px;border:1px solid var(--act);background:none;color:var(--act);font-weight:600}
    button.main{width:100%;min-height:56px;background:var(--act);color:var(--on);font-size:17px}button:disabled{opacity:.5}:focus-visible{outline:3px solid var(--act);outline-offset:2px}
    form{display:flex;flex-direction:column;gap:8px;margin-top:24px}label{font-weight:600}input{height:52px;padding:0 14px;border:1px solid var(--field);background:none;min-width:0}
    #pin{font-size:28px;letter-spacing:.15em;font-variant-numeric:tabular-nums}#status{display:flex;align-items:center;gap:8px;margin:4px 0 24px;color:var(--mute)}
    #status i{width:9px;height:9px;border-radius:50%;border:2px solid var(--bad)}#status.on i{background:var(--ok);border-color:var(--ok)}#msg{color:var(--bad);font-weight:600}
    ul{list-style:none;margin:0;padding:0}li{padding:16px;border-radius:12px;margin-bottom:8px;overflow-wrap:anywhere}li.live{background:var(--soft)}li strong{display:block}
    li span{color:var(--mute);font-variant-numeric:tabular-nums}li.bad span{color:var(--bad)}li.ok span{color:var(--ok)}.bar{height:10px;border-radius:5px;background:var(--slot);overflow:hidden;margin:10px 0}.bar b{display:block;height:100%;background:#5b8cff}
    .acts{display:flex;flex-wrap:wrap;gap:8px;margin-top:10px}.acts button{min-height:44px;border-color:var(--line)}footer{margin-top:32px;padding-top:16px;border-top:1px solid var(--line);color:var(--mute);font-size:15px}
    """

    static let js = """
    const $=i=>document.getElementById(i),H={'X-PkgDrop':'1','Content-Type':'application/json'};
    const say=t=>{$('msg').textContent=t||'';$('msg').hidden=!t};
    async function api(p,d){let r;try{r=await fetch('/api/'+p,{method:'POST',headers:H,body:JSON.stringify(d||{})})}catch(e){throw Error(W.gone)}
     const j=await r.json().catch(()=>({}));if(r.status===401&&p!=='login'){location.reload()}if(!r.ok)throw Error(j.error||W.gone);return j}
    if($('login'))$('login').onsubmit=async e=>{e.preventDefault();say('');try{await api('login',{pin:$('pin').value});location.reload()}catch(x){say(x.message)}};
    else{
    let last='',gone=false;
    const run=async f=>{say('');try{await f()}catch(e){say(e.message)}tick()};
    function row(i){const li=document.createElement('li'),n=document.createElement('strong'),s=document.createElement('span'),a=document.createElement('div');
     const live=['fetching','connecting','sending','paused'].includes(i.state);li.className=live?'live':i.state==='failed'||i.state==='held'?'bad':i.state==='done'?'ok':'';
     n.textContent=i.title;s.textContent=i.text;li.append(n);
     if(live){const b=document.createElement('div'),f=document.createElement('b');b.className='bar';b.setAttribute('role','progressbar');b.setAttribute('aria-valuenow',i.percent);f.style.width=i.percent+'%';b.append(f);li.append(b)}
     li.append(s);a.className='acts';const act=(t,p,q)=>{const b=document.createElement('button');b.textContent=t;b.onclick=()=>{if(!q||confirm(q))run(()=>api(p,{id:i.id}))};a.append(b)};
     if(i.state==='sending'||i.state==='fetching')act(W.pause,'pause');if(i.state==='paused'||i.state==='parked')act(W.resume,'resume');if(i.state==='failed')act(W.retry,'retry');if(i.state==='held'||i.blocked)act(W.anyway,'anyway');
     live?act(W.cancel,'remove',W.sure):act(W.remove,'remove');li.append(a);return li}
    async function tick(){let r;try{r=await fetch('/api/state')}catch(e){gone=true;say(W.gone);return}if(r.status===401)return location.reload();if(gone){gone=false;say('')}
     const t=await r.text();if(t===last)return;last=t;const s=JSON.parse(t);$('status').className=s.online?'on':'';$('status').lastChild.textContent=s.console?s.console+' '+(s.online?W.online:W.offline):W.none;
     $('box').hidden=!s.items.length;let g='';$('list').replaceChildren(...s.items.flatMap(i=>{const r=[row(i)];if(i.group!==g){g=i.group;const h=document.createElement('li');h.textContent=g;h.style.cssText='border:0;background:none;padding:14px 0 4px;font-weight:600;color:var(--mute)';r.unshift(h)}return r}))}
    const put=f=>new Promise((ok,no)=>{const x=new XMLHttpRequest();x.open('PUT','/api/upload/'+encodeURIComponent(f.name));x.setRequestHeader('X-PkgDrop','1');
     x.upload.onprogress=e=>{$('up').hidden=false;$('up').textContent=W.upload+Math.floor(e.total?e.loaded/e.total*100:0)+'%'};
     x.onload=()=>{let j={};try{j=JSON.parse(x.responseText)}catch(e){}x.status===200?ok():no(Error(j.error||W.broken))};x.onerror=()=>no(Error(W.broken));x.send(f)});
    $('pick').onclick=()=>$('file').click();
    $('file').onchange=async e=>{const bad=[];say('');$('pick').disabled=true;for(const f of [...e.target.files]){if(!/\\.pkg$/i.test(f.name)){bad.push(f.name+': '+W.notpkg);continue}try{await put(f)}catch(x){bad.push(f.name+': '+x.message)}}
     $('pick').disabled=false;$('up').hidden=true;$('file').value='';await tick();say(bad.join(' '))};
    $('link').onsubmit=e=>{e.preventDefault();run(async()=>{await api('link',{url:$('url').value});$('url').value=''})};
    tick();setInterval(tick,1500)}
    """
}
