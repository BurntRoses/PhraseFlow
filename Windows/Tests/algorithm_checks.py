"""Assertions for live assets, formatting, anchored choices, import and private/idempotent learning."""
import tempfile,uuid
from speech_smoke import W,k,d,call,json
from pathlib import Path

def check():
    count=call('catalog',text='')['count'];assert count>10000, f'Builtin catalogue truncated (CRLF?): {count}'
    assert call('catalog',text='北京市')['items'][0]['word']=='北京市'
    group='科学与技术'; first=call('catalog',group=group,limit=4); second=call('catalog',group=group,limit=2,offset=2)
    assert second['count']==first['count'] and second['items']==first['items'][2:] and all(x['subject'] in {'自然科学','技术工程'} for x in first['items'])
    w=first['items'][0]['word']; assert call('catalog',group=group,hidden=[w])['count']==first['count']-1
    assert [i['word'] for i in call('catalog',group=group,hidden=[w],removed=True)['items']]==[w]
    assert call('catalog',group=group,overrides=[w])['count']==first['count']-1
    assert not call('catalog',group=group,offset=first['count'])['items']
    saved={'id':str(uuid.uuid4()),'spoken':'测验','spelling':'测试'}
    retained=call('learn',id=str(uuid.uuid4()),before='今天',text='今天',blocked=['测试'],learned=[saved],learning=True,collect=False)
    assert any(x['id'].lower()==saved['id'] for x in retained['learned'])
    # A second save on the same recording is not a second vote. Reverting withdraws just that vote.
    for a,b in [('请检查 PhraseFlaw 的构建日志。','请检查 PhraseFlow 的构建日志。'),
                ('科学实验讨论氯水。','科学实验讨论卤水。')]:
        one,two=str(uuid.uuid4()),str(uuid.uuid4())
        def vote(take,before,after,ledger):return call('learn',id=take,before=before,text=after,learned=ledger,collect=False,learning=True)['learned']
        ledger=vote(one,a,b,[]);assert len(ledger)==1,(a,b,ledger)
        term_id=ledger[0]['id'];ledger=vote(one,a,b,ledger);assert len(ledger[0]['scope']['observations'])==1
        ledger=vote(two,a,b,ledger);assert len(ledger)==1 and ledger[0]['id']==term_id
        def records(entry):return {o['record'].lower() for o in entry['scope']['observations']}
        assert records(ledger[0])=={one,two};ledger=vote(one,b,a,ledger)
        assert len(ledger)==1 and records(ledger[0])=={two};assert not vote(two,b,a,ledger)
    fixtures=json.loads((W/'Tests/format-fixtures.json').read_text('utf-8-sig'))
    for r in fixtures:
        actual=call('render',level=r['level'],text=r['text'],proof=r.get('proof',True))['text']
        assert actual==r['expect'],(r.get('case',r['text']),r['expect'],actual)
    def choice(at,left,right):return dict(heard='梨',word='黎',at=at,left=left,right=right)
    pool=[choice(0,'','和'),choice(2,'和','')];src='梨和梨'
    assert call('choose',text=src,choices=pool,picked=[pool[1]])['text']=='梨和黎'
    try:call('choose',text='新'+src,choices=pool,picked=pool)
    except ValueError:pass
    else:raise AssertionError('stale anchors accepted')
    # Swift grapheme offsets, not UTF-16 code units: a joined emoji is one grapheme.
    c=choice(1,'👩‍💻','');assert call('choose',text='👩‍💻梨',choices=[c],picked=[c])['text']=='👩‍💻黎'
    with tempfile.TemporaryDirectory() as tmp:
        for encoding in ['utf-8-sig','utf-16','gb18030']:
            p=Path(tmp)/'个人词.txt';p.write_text('菁杭州航\r\n如流小组',encoding=encoding);r=call('import',path=str(p));assert [x['spelling'] for x in r['terms']]==['菁杭州航','如流小组'],(encoding,r)
        p=Path(tmp)/'实验.dict.yaml';p.write_text('---\nname: sample\n...\n如流小组\tru liu\t1000\n',encoding='utf-8');assert call('import',path=str(p))['terms'][0]['spelling']=='如流小组'
    f=None; ids=[str(uuid.uuid4()) for _ in range(4)];text='开始校验 PhraseZephyr。'
    def learn(text,i,f):return call('learn',id=i,before=text,text=text,source=text,frequency=f,collect=True,learning=False)
    for idx in [0,0,1]:r=learn(text,ids[idx],f);f=r['frequency'];assert not any(x['spelling']=='PhraseZephyr' for x in r['words'])
    r=learn(text,ids[2],f);assert any(x['spelling']=='PhraseZephyr' and x['count']==3 for x in r['words']),r['words']
    f=call('forget',text='PhraseZephyr',frequency=r['frequency'])['frequency'];assert not any(x['spelling']=='PhraseZephyr' for x in learn(text,ids[3],f)['words'])
    r=learn('密码是 PhraseZephyr',ids[0],None);assert not r['words'] and not r['frequency']['takes']
    print(f'PASS {count} built-in spellings; catalog shelves/paging/hide/restore, two correction ledgers (deduplicate, withdraw), preserved dormant memory, {len(fixtures)} format fixtures, anchored Unicode edits, stale anchors, 4 imports, repeated votes, exclusion and privacy.')
if __name__=='__main__':
    try:check()
    finally:d.pf_core_destroy(k)
