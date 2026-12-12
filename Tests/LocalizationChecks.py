# Validate translation coverage and argument preservation, including plural substitutions.
import json,pathlib,plistlib,re,subprocess,sys
root=pathlib.Path(__file__).resolve().parents[1]
languages = ['de', 'es', 'fr', 'ja', 'nl', 'sv', 'zh-Hans']
token=re.compile(r'%(?:(\d+)\$)?(lld|ld|d|@|f)')
def args(text):
 out={};i=0
 for m in token.finditer(text):
  i+=1;out[int(m[1]) if m[1] else i]=m[2]
 return out
def values(node):
 if 'stringUnit' in node:yield node['stringUnit']['value']
 for v in node.get('variations',{}).values():
  for child in v.values():yield from values(child)
errors=[]
for file in ['Localizable.xcstrings']:
 c=json.loads((root/file).read_text())
 for k,e in c['strings'].items():
  if not e.get('shouldTranslate',True):continue
  for lang in languages:
   loc=e.get('localizations',{}).get(lang)
   if loc is None:errors.append((file,k,lang,'missing'));continue
   expanded=list(values(loc))
   if not expanded or any(not value.strip() for value in expanded):
    errors.append((file,k,lang,"empty translation"))
   def check_states(node):
    if 'stringUnit' in node and node['stringUnit'].get('state') not in {'translated', 'machine_translated'}:
     errors.append((file,k,lang,'unfinished translation'))
    for value in node.values():
     if isinstance(value,dict):check_states(value)
   check_states(loc)
   # Preserve links and embedded SF Symbols in translated help and onboarding text.
   for value in expanded:
    if re.findall(r'https?://[^\s)]+',value)!=re.findall(r'https?://[^\s)]+',k):
     errors.append((file,k,lang,'link mismatch'))
    symbols=lambda text: sorted(ch for ch in text if 0xF0000 <= ord(ch) <= 0x10FFFD)
    if symbols(value)!=symbols(k):errors.append((file,k,lang,'symbol mismatch'))
   while any('%#@' in v for v in expanded):
    next_values=[]
    for value in expanded:
     match=re.search(r'%#@(\w+)@',value)
     if not match:next_values.append(value);continue
     sub=loc.get('substitutions',{}).get(match[1])
     if sub is None:
      errors.append((file,k,lang,'undefined substitution '+match[1]));continue
     for form in values(sub):
      form=form.replace('%arg',f'%{sub["argNum"]}${sub["formatSpecifier"]}')
      next_values.append(value.replace(match[0],form))
    expanded=next_values
   for value in expanded:
    if args(value)!=args(k):errors.append((file,k,lang,'placeholder mismatch',value,args(k),args(value)))

 print(file,len(c['strings']),'keys checked')
# An optional DerivedData directory also checks the compiler's extracted keys.
if len(sys.argv) > 1:
 derived = pathlib.Path(sys.argv[1])
 extracted = list((derived / 'Build/Intermediates.noindex').rglob('*.stringsdata'))
 if not extracted:errors.append(('No compiler-extracted strings found', str(derived)))
 for path in extracted:
  for entry in json.loads(path.read_text()).get('tables', {}).get('Localizable', []):
   if entry['key'] not in c['strings']:
    errors.append((path.name, entry['key'], 'missing catalog key'))
 resources = derived / 'Build/Products/Debug/WriterTex.app/Contents/Resources'
 extension = derived / 'Build/Products/Debug/WriterTex.app/Contents/PlugIns/WriterTexCiteTex.appex/Contents/Resources'
 for bundle in [resources, extension]:
  for lang in languages:
   strings = bundle / (lang + '.lproj') / 'Localizable.strings'
   if not strings.is_file():
    errors.append((str(bundle), lang, 'missing bundled catalog'))
    continue
   compiled = plistlib.loads(subprocess.check_output(['plutil','-convert','binary1','-o','-',str(strings)]))
   for key,entry in c['strings'].items():
    if not entry.get('shouldTranslate',True):continue
    loc = entry.get('localizations',{}).get(lang,{})
    if 'stringUnit' in loc and not loc.get('substitutions'):
     if compiled.get(key)!=loc['stringUnit']['value']:
      errors.append((str(bundle),key,lang,'bundled translation differs from catalog'))
print('Errors:',len(errors))
for e in errors:print(e)
raise SystemExit(bool(errors))
