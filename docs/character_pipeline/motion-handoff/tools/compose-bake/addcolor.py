# 加追蹤色（綠身洋紅尖）：python -I addcolor.py 片名 ...
import json,sys
p='scripts/flowhmr_prop_colors.json';t=open(p,encoding='utf-8',newline='').read();J=json.loads(t);V='{"shaft": "green", "tip": [140, 175, 120, 255, 60, 255]}'
add=''.join(f',\n "{k}": {V}' for k in sys.argv[1:] if k not in J)
if add:
    j=t.rstrip()[:t.rstrip().rindex('}')].rstrip();t2=j+add+'\n}\n';json.loads(t2);open(p,'w',encoding='utf-8',newline='').write(t2)
print('added',add.count('\n'))
