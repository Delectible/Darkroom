import os
import re
R='android/app/src/main/res'
def tv(id, size, color, extra='', text='', num=False, vis=True):
    font = 'NUMFONT' if num else 'BODYFONT'
    return f'''        <TextView
            android:id="@+id/{id}"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:textColor="{color}"
            android:textSize="{size}sp"{extra}
            {font}{'' if vis else chr(10)+'            android:visibility="gone"'}{(chr(10)+'            android:text="'+text+'"') if text else ''} />
'''
def countbox(big):
    return f'''    <LinearLayout
        android:id="@+id/countBox"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="vertical">
{tv('partyLabel', 10, '#F2C14E', chr(10)+'            android:letterSpacing="0.14"', 'PARTY PHOTOS', vis=False)}        <ViewFlipper
            android:id="@+id/countFlip"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:inAnimation="@anim/widget_count_in"
            android:outAnimation="@anim/widget_count_out">
{ind(tv('count0', big, '#F3EEE6', chr(10)+'            android:includeFontPadding="false"', '3', num=True),4)}{ind(tv('count1', big, '#F3EEE6', chr(10)+'            android:includeFontPadding="false"', '3', num=True),4)}        </ViewFlipper>
{tv('label', 14, '#D9F3EEE6', chr(10)+'            android:maxLines="2"'+chr(10)+'            AUTOSIZE', 'photos developing')}        <Chronometer
            android:id="@+id/next"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:layout_marginTop="4dp"
            android:maxLines="1"
            android:textColor="#9C978F"
            android:textSize="12sp"
            BODYFONT />
{tv('idle', 13, '#D9F3EEE6', chr(10)+'            android:layout_marginTop="6dp"'+chr(10)+'            android:lineSpacingExtra="3dp"'+chr(10)+'            android:maxLines="4"', 'Nothing taken yet. Start shooting now!', vis=False).replace('android:maxLines="4"', 'android:maxLines="4"'+chr(10)+'            AUTOSIZE')}    </LinearLayout>
'''
def printbox(center):
    return f'''    <LinearLayout
        android:id="@+id/printBox"
        android:layout_width="match_parent"
        android:layout_height="0dp"
        android:layout_weight="1"
        android:orientation="vertical"
        android:visibility="gone">
        <ImageView
            android:id="@+id/print"
            android:layout_width="match_parent"
            android:layout_height="0dp"
            android:layout_marginTop="6dp"
            android:layout_weight="1"
            android:contentDescription="@null"
            android:scaleType="fitCenter" />
        <TextView
            android:id="@+id/printCaption"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginTop="4dp"
            android:gravity="{'center_horizontal' if center else 'start'}"
            android:maxLines="2"
            AUTOSIZE
            android:textColor="#9C978F"
            android:textSize="12sp"
            BODYFONT />
    </LinearLayout>
'''
def header(small):
    if small:
        return '''    <LinearLayout
        android:id="@+id/header"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:gravity="center_vertical"
        android:orientation="horizontal">
        <TextView
            android:id="@+id/wordmark"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:letterSpacing="0.15"
            android:text="DARKROOM"
            android:textColor="#FF5A4F"
            android:textSize="11sp"
            BODYFONT />
        <ImageView
            android:id="@+id/partyTag"
            android:layout_width="16dp"
            android:layout_height="4dp"
            android:layout_marginStart="6dp"
            android:contentDescription="@null"
            android:src="@drawable/widget_party_tag"
            android:visibility="gone" />
        <FrameLayout
            android:layout_width="0dp"
            android:layout_height="1dp"
            android:layout_weight="1" />
        <ImageView
            android:id="@+id/mark"
            android:layout_width="28dp"
            android:layout_height="28dp"
            android:contentDescription="@null"
            android:src="@drawable/widget_mark_eyeless" />
    </LinearLayout>
'''
    return '''    <LinearLayout
        android:id="@+id/header"
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:gravity="center_vertical"
        android:orientation="horizontal">
        <ImageView
            android:id="@+id/mark"
            android:layout_width="20dp"
            android:layout_height="20dp"
            android:layout_marginEnd="6dp"
            android:contentDescription="@null"
            android:src="@drawable/widget_mark_eyeless" />
        <TextView
            android:id="@+id/wordmark"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:letterSpacing="0.15"
            android:text="DARKROOM"
            android:textColor="#FF5A4F"
            android:textSize="11sp"
            BODYFONT />
        <ImageView
            android:id="@+id/partyTag"
            android:layout_width="16dp"
            android:layout_height="4dp"
            android:layout_marginStart="6dp"
            android:contentDescription="@null"
            android:src="@drawable/widget_party_tag"
            android:visibility="gone" />
    </LinearLayout>
'''
spacer='''    <FrameLayout
        android:id="@+id/spacer"
        android:layout_width="match_parent"
        android:layout_height="0dp"
        android:layout_weight="1" />
'''
def ind(t,n): return ''.join((' '*n+l if l.strip() else l) for l in t.splitlines(True))
small=f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Darkroom's home screen widget, small (DarkroomWidget.kt): what's in the
     developer, a Party Roll, or the latest print. Same design as the
     iPhone's. Made by tool/android/widget_layouts.py (layout-v26: the same
     in the app's own fonts): edit that, not this. -->
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:background="@drawable/widget_bg"
    android:orientation="vertical"
    android:padding="16dp">
{header(True)}{spacer}{countbox(56)}{printbox(True)}</LinearLayout>
'''
cells=''.join(f'''        <ImageView
            android:id="@+id/cell{i}"
            android:layout_width="0dp"
            android:layout_height="match_parent"
            android:layout_weight="1"{'' if i==1 else chr(10)+'            android:layout_marginStart="6dp"'}
            android:contentDescription="@null"
            android:scaleType="fitCenter" />
''' for i in (1,2,3))
medium=f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Darkroom's home screen widget, wide (DarkroomWidget.kt): the count (or
     a Party Roll, or the latest print), and up to three cameras (tap one to
     open on it), each drawn as a square tile that shrinks to fit, three of
     them staggered. Made by tool/android/widget_layouts.py: edit that. -->
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:background="@drawable/widget_bg"
    android:orientation="horizontal"
    android:padding="14dp">
    <LinearLayout
        android:id="@+id/left"
        android:layout_width="120dp"
        android:layout_height="match_parent"
        android:orientation="vertical">
{ind(header(False),4)}{ind(spacer,4)}{ind(countbox(50),4)}{ind(printbox(False),4)}    </LinearLayout>
    <LinearLayout
        android:id="@+id/tiles"
        android:layout_width="0dp"
        android:layout_height="match_parent"
        android:layout_marginStart="12dp"
        android:layout_weight="1"
        android:orientation="horizontal">
{cells}    </LinearLayout>
    <TextView
        android:id="@+id/empty"
        android:layout_width="0dp"
        android:layout_height="match_parent"
        android:layout_marginStart="12dp"
        android:layout_weight="1"
        android:background="@drawable/widget_tile"
        android:gravity="center"
        android:padding="10dp"
        android:text="Your most-used cameras show here"
        android:textColor="#9C978F"
        android:textSize="12sp"
        android:visibility="gone"
        BODYFONT />
</LinearLayout>
'''
def wide_text(t):
    # (the words that can run long wrap to two lines instead of being cut)
    for v in ('label', 'idle'):
        t = t.replace(f'android:id="@+id/{v}"\n            android:layout_width="wrap_content"', f'android:id="@+id/{v}"\n            android:layout_width="match_parent"')
        t = t.replace(f'android:id="@+id/{v}"\n                android:layout_width="wrap_content"', f'android:id="@+id/{v}"\n                android:layout_width="match_parent"')
    return t

small, medium = wide_text(small), wide_text(medium)
for name, text in [('widget_small', small), ('widget_medium', medium)]:
    base = re.sub(r'\n\s*BODYFONT', '', text).replace('NUMFONT', 'android:fontFamily="sans-serif-condensed"')
    base = base.replace('AUTOSIZE', 'android:ellipsize="end"')
    text = text.replace('AUTOSIZE', 'android:ellipsize="end"')
    v26 = text.replace('NUMFONT','android:fontFamily="@font/barlow_condensed_semibold"').replace('BODYFONT','android:fontFamily="@font/barlow_semicondensed_medium"')
    assert 'FONT' not in base.replace('fontFamily','') , name
    open(f'{R}/layout/{name}.xml','w').write(base)
    open(f'{R}/layout-v26/{name}.xml','w').write(v26)
print('ok')
