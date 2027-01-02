import glob, plistlib, collections, os, sys
LANGS={"ko":["ko"],"ja":["ja"],"zh-Hans":["zh_CN","zh-Hans"],"zh-Hant":["zh_TW","zh-Hant"],"es":["es"],"fr":["fr"],"de":["de"],"pt-BR":["pt_BR","pt-BR","pt"],"vi":["vi"]}
T="""Take Screenshot|Quick Look|Get Current App|Current App|Action Button|Back Tap|Accessibility|Touch|Shortcut|Shortcuts|Settings|Photos|History|Add Shortcut|Edit|Done|Cancel|Continue|Back|OK|Save to Photos|Saved to Photos|Copied|Copy Text|Delete|Clear All|Clear History|Privacy|Privacy Policy|About|Version|License|Translate|Translation|Translated|Original|Download|Downloading…|Downloading|Ready|Not Available|Not available|Add Language|Translate From|Translate Into|Translate To|Available Offline|Chinese (Mandarin, Simplified)|Chinese (Mandarin, Traditional)|Turn On|Don't Ask Again|Choose Photo|Report a Problem|Open Shortcuts|Mail|None|Copy Translation|Copy|Waiting…|Translating…|More|English (US)|English (UK)|Spanish (Spain)|Portuguese (Brazil)|Language|Languages|Screenshot|Text|Support|Search|No History|Show Original|Double Tap|Triple Tap|Credits|Your Name|Name|Target Language|Source App|Dictionary""".split("|")
want=set(T); hits=collections.defaultdict(collections.Counter); src=collections.defaultdict(set)
n=lambda s:s.replace("’","'")
def pick(d,ls):
    for l in ls:
        if l in d: return d[l]
def add(tabs,name):
    en=tabs.get("en") or tabs.get("English") or {}
    for k,v in en.items():
        if isinstance(v,str) and n(v) in want:
            row=[]
            for l,ls in LANGS.items():
                x=(pick(tabs,ls) or {}).get(k); row.append(x if isinstance(x,str) else "-")
            if all(x=="-" for x in row): continue
            hits[n(v)][tuple(row)]+=1; src[n(v),tuple(row)].add(name)
c=0
for root in sys.argv[1:]:
    for d,ds,fs in os.walk(root):
        for f in fs:
            if f.endswith(".loctable"):
                try: add(plistlib.load(open(os.path.join(d,f),"rb")), d.split("/")[-1]+"/"+f); c+=1
                except Exception: pass
        if "en.lproj" in ds:
            for f in glob.glob(glob.escape(d)+"/en.lproj/*.strings"):
                tabs={}
                for l in ["en"]+[x for ls in LANGS.values() for x in ls]:
                    p=f.replace("en.lproj",l+".lproj")
                    try: tabs[l]=plistlib.load(open(p,"rb"))
                    except Exception: pass
                add(tabs,d.split("/")[-1]+"/"+os.path.basename(f)); c+=1
print("TERMS files",c)
for t in T:
    rows=hits[t].most_common()
    fav=lambda r:-10*any(w in s for s in src[t,r[0]] for w in ("Workflow","ActionKit","Shortcut","Translat","AccessibilitySettings"))-min(r[1],9)
    for r,k in sorted(rows,key=fav)[:4]:
        print("TERMS",t,"=>"," | ".join(r),"##",k,",".join(sorted(src[t,r])[:3]))
    if not rows: print("TERMS",t,"=> NOTHING")
