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
        <ViewFlipper
            android:id="@+id/countFlip"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:animateFirstView="false"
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
{tv('idle', 13, '#D9F3EEE6', chr(10)+'            android:layout_marginTop="6dp"'+chr(10)+'            android:lineSpacingExtra="3dp"'+chr(10)+'            android:maxLines="4"', 'Nothing taken yet. Start shooting now!', vis=False).replace('android:maxLines="4"', 'android:maxLines="4"'+chr(10)+'            AUTOSIZE')}{tv('partyName', 13, '#D9F3EEE6', chr(10)+'            android:layout_marginTop="6dp"'+chr(10)+'            android:maxLines="1"'+chr(10)+'            AUTOSIZE', vis=False)}{tv('hours', 12, '#9C978F', chr(10)+'            android:layout_marginTop="2dp"'+chr(10)+'            android:maxLines="1"'+chr(10)+'            AUTOSIZE', vis=False)}    </LinearLayout>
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
        <!-- (the name takes what's left and shrinks to fit: the rabbit is
             never pushed off a narrow widget; no party tag here) -->
        <TextView
            android:id="@+id/wordmark"
            android:layout_width="0dp"
            android:layout_height="16dp"
            android:layout_weight="1"
            android:gravity="center_vertical"
            android:letterSpacing="0.15"
            android:maxLines="1"
            android:text="DARKROOM"
            android:textColor="#FF5A4F"
            android:textSize="11sp"
            BODYFONT WORDSIZE />
        <ImageView
            android:id="@+id/partyTag"
            android:layout_width="0dp"
            android:layout_height="0dp"
            android:contentDescription="@null"
            android:visibility="gone" />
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
{header(True)}{spacer}{countbox(56)}{printbox(True)}    <!-- tall and narrow: the cameras as stacked chevron rows (DarkroomWidget.column) -->
    <FrameLayout
        android:id="@+id/column"
        android:layout_width="match_parent"
        android:layout_height="150dp"
        android:layout_marginTop="10dp"
        android:visibility="gone">
        <ImageView
            android:id="@+id/columnBand"
            android:layout_width="match_parent"
            android:layout_height="match_parent"
            android:contentDescription="@null"
            android:scaleType="fitXY" />
        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="match_parent"
            android:orientation="vertical">
            <FrameLayout android:id="@+id/row1" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" />
            <FrameLayout android:id="@+id/row2" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" />
            <FrameLayout android:id="@+id/row3" android:layout_width="match_parent" android:layout_height="0dp" android:layout_weight="1" />
        </LinearLayout>
    </FrameLayout>
</LinearLayout>
'''

def band(extra=''):
    # the chevron band: one picture (DarkroomWidget.band) and three taps over it
    taps=''.join(f'''            <FrameLayout
                android:id="@+id/tap{i}"
                android:layout_width="0dp"
                android:layout_height="match_parent"
                android:layout_weight="1" />
''' for i in (1,2,3))
    return f'''    <FrameLayout
        android:id="@+id/tiles"{extra}>
        <ImageView
            android:id="@+id/band"
            android:layout_width="match_parent"
            android:layout_height="match_parent"
            android:contentDescription="@null"
            android:scaleType="fitXY" />
        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="match_parent"
            android:orientation="horizontal">
{taps}        </LinearLayout>
    </FrameLayout>
'''

medium=f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Darkroom's home screen widget, wide (DarkroomWidget.kt): the count (or
     a Party Roll, or the latest print), and up to three cameras (tap one to
     open on it) in a chevron band: slices of the same area split by lines
     leaning apart, drawn as one picture with a tap over each. Made by tool/android/widget_layouts.py: edit that. -->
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
{band(chr(10)+'        android:layout_width="0dp"'+chr(10)+'        android:layout_height="match_parent"'+chr(10)+'        android:layout_marginStart="12dp"'+chr(10)+'        android:layout_weight="1"')}    <TextView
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
def stat(i):
    gap = '' if i % 2 == 1 else '\n                android:layout_marginStart="6dp"'
    return f'''            <LinearLayout
                android:id="@+id/stat{i}"
                android:layout_width="0dp"
                android:layout_height="match_parent"
                android:layout_weight="1"{gap}
                android:background="@drawable/widget_tile"
                android:gravity="center_vertical"
                android:orientation="vertical"
                android:paddingStart="9dp"
                android:paddingTop="7dp"
                android:paddingEnd="9dp"
                android:paddingBottom="7dp"
                android:visibility="gone">
                <TextView
                    android:id="@+id/statValue{i}"
                    android:layout_width="match_parent"
                    android:layout_height="25dp"
                    android:ellipsize="end"
                    android:gravity="center_vertical"
                    android:includeFontPadding="false"
                    android:maxLines="1"
                    android:textColor="#F3EEE6"
                    android:textSize="21sp"
                    NUMFONT STATSIZE />
                <TextView
                    android:id="@+id/statLabel{i}"
                    android:layout_width="match_parent"
                    android:layout_height="wrap_content"
                    android:layout_marginTop="2dp"
                    android:ellipsize="end"
                    android:maxLines="2"
                    android:textColor="#9C978F"
                    android:textSize="11sp"
                    BODYFONT />
            </LinearLayout>
'''

large=f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Darkroom's home screen widget, big square (DarkroomWidget.kt): the count
     (or a Party Roll, or the latest print) top left, up to four stats top
     right, the cameras across the bottom in the chevron band. Made by
     tool/android/widget_layouts.py: edit that. -->
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:background="@drawable/widget_bg"
    android:orientation="vertical"
    android:padding="14dp">
    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="0dp"
        android:layout_weight="1"
        android:orientation="horizontal">
        <LinearLayout
            android:id="@+id/left"
            android:layout_width="130dp"
            android:layout_height="match_parent"
            android:orientation="vertical">
{ind(header(False),8)}{ind(spacer,8)}{ind(countbox(50),8)}{ind(printbox(False),8)}        </LinearLayout>
        <LinearLayout
            android:id="@+id/stats"
            android:layout_width="0dp"
            android:layout_height="match_parent"
            android:layout_marginStart="12dp"
            android:layout_weight="1"
            android:gravity="bottom"
            android:orientation="vertical">
            <LinearLayout
                android:id="@+id/statRow1"
                android:layout_width="match_parent"
                android:layout_height="0dp"
                android:layout_weight="1"
                android:orientation="horizontal">
{ind(stat(1),4)}{ind(stat(2),4)}            </LinearLayout>
            <LinearLayout
                android:id="@+id/statRow2"
                android:layout_width="match_parent"
                android:layout_height="0dp"
                android:layout_weight="1"
                android:layout_marginTop="6dp"
                android:orientation="horizontal">
{ind(stat(3),4)}{ind(stat(4),4)}            </LinearLayout>
        </LinearLayout>
    </LinearLayout>
{band(chr(10)+'        android:layout_width="match_parent"'+chr(10)+'        android:layout_height="132dp"'+chr(10)+'        android:layout_marginTop="10dp"')}    <TextView
        android:id="@+id/empty"
        android:layout_width="match_parent"
        android:layout_height="132dp"
        android:layout_marginTop="10dp"
        android:background="@drawable/widget_tile"
        android:gravity="center"
        android:text="Your most-used cameras show here"
        android:textColor="#9C978F"
        android:textSize="12sp"
        android:visibility="gone"
        BODYFONT />
</LinearLayout>
'''
def wide_text(t):
    # (the words that can run long wrap to two lines instead of being cut)
    for v in ('label', 'idle', 'partyName', 'hours'):
        t = t.replace(f'android:id="@+id/{v}"\n            android:layout_width="wrap_content"', f'android:id="@+id/{v}"\n            android:layout_width="match_parent"')
        t = t.replace(f'android:id="@+id/{v}"\n                android:layout_width="wrap_content"', f'android:id="@+id/{v}"\n                android:layout_width="match_parent"')
    return t

small, medium, large = wide_text(small), wide_text(medium), wide_text(large)
for name, text in [('widget_small', small), ('widget_medium', medium), ('widget_large', large)]:
    base = re.sub(r'\n\s*BODYFONT', '', text).replace('NUMFONT', 'android:fontFamily="sans-serif-condensed"')
    base = base.replace('AUTOSIZE', 'android:ellipsize="end"')
    text = text.replace('AUTOSIZE', 'android:ellipsize="end"')
    base = base.replace(' STATSIZE', '').replace(' WORDSIZE', '')
    text = text.replace(' WORDSIZE', chr(10)+'            android:autoSizeTextType="uniform"'+chr(10)+'            android:autoSizeMinTextSize="7sp"'+chr(10)+'            android:autoSizeMaxTextSize="11sp"'+chr(10)+'            android:autoSizeStepGranularity="0.5sp"')
    v26 = text.replace(' STATSIZE', chr(10)+'                    android:autoSizeTextType="uniform"'+chr(10)+'                    android:autoSizeMinTextSize="12sp"'+chr(10)+'                    android:autoSizeMaxTextSize="21sp"'+chr(10)+'                    android:autoSizeStepGranularity="1sp"').replace('NUMFONT','android:fontFamily="@font/barlow_condensed_semibold"').replace('BODYFONT','android:fontFamily="@font/barlow_semicondensed_medium"')
    assert 'FONT' not in base.replace('fontFamily','') , name
    open(f'{R}/layout/{name}.xml','w').write(base)
    open(f'{R}/layout-v26/{name}.xml','w').write(v26)
print('ok')
