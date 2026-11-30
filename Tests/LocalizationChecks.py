# Validate translation coverage and argument preservation, including plural substitutions.
import collections,json,pathlib,re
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
for file in ['Localizable.xcstrings','WriterTexCiteTex/Localizable.xcstrings']:
 c=json.loads((root/file).read_text())
 for k,e in c['strings'].items():
  if not e.get('shouldTranslate',True):continue
  for lang in ['de','fr']:
   loc=e.get('localizations',{}).get(lang)
   if loc is None:errors.append((file,k,lang,'missing'));continue
   expanded=list(values(loc))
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
print('Errors:',len(errors))
for e in errors:print(e)
raise SystemExit(bool(errors))
