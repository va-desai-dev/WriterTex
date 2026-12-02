# Validate translation coverage and argument preservation, including plural substitutions.
import json,pathlib,re,sys
root=pathlib.Path(__file__).resolve().parents[1]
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
 languages = sorted({lang for entry in c['strings'].values() for lang in entry.get('localizations', {})} - {c['sourceLanguage']})
 for k,e in c['strings'].items():
  if not e.get('shouldTranslate',True):continue
  for lang in languages:
   loc=e.get('localizations',{}).get(lang)
   if loc is None:errors.append((file,k,lang,'missing'));continue
   expanded=list(values(loc))
   if not expanded or any(not value.strip() for value in expanded):
    errors.append((file,k,lang,"empty translation"))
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
   if not (bundle / (lang + '.lproj') / 'Localizable.strings').is_file():
    errors.append((str(bundle), lang, 'missing bundled catalog'))
print('Errors:',len(errors))
for e in errors:print(e)
raise SystemExit(bool(errors))
