#!/usr/bin/env python3
"""Baut kurs.json (Kapitel, Lektionen, Schritte). Aufruf: python3 tools/kurs.py"""
import json, os
HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(HERE, '..', 'Klavierzeit', 'Resources')
songs = {s['id']: s for s in json.load(open(os.path.join(RES, 'songs.json'), encoding='utf8'))}


def info(titel, text, tasten=None, finger=None, hand='R', song=None, von=0, bis=1):
    """Erklärung, dazu auf Wunsch Tasten oder ein paar Takte aus einem Stück."""
    d = dict(art='info', titel=titel, text=text, hand=hand)
    if song: assert bis < len(songs[song]['bars']), song; d.update(song=song, von=von, bis=bis)
    if tasten: d['tasten'] = tasten
    if finger: d['finger'] = finger
    return d


def tasten(titel, noten, hand='R', anzahl=8):
    return dict(art='tasten', titel=titel, noten=noten, hand=hand, anzahl=anzahl)


def spiel(song, modus='ueben', hand='B', von=None, bis=None, tempo=100, titel=None, pedal=False, toene=False, tipp=None):
    s = songs[song]
    has = {e['h'] for e in s['events']}
    assert hand == 'B' or hand in has, (song, hand)
    n = len(s['bars'])
    d = dict(art='spiel', song=song, modus=modus, hand=hand, tempo=tempo, titel=titel or s['title'])
    if toene: d['nurToene'] = True
    if tipp is not None: d['tipp'] = tipp      # ersetzt den Tipp des Stücks
    if pedal: assert s.get('pedal'), song; d['pedal'] = True
    if von is not None: assert 0 <= von <= bis < n, song; d.update(von=von, bis=bis)
    return d


kurs = [
 dict(titel='Loslegen', text='Die rechte Hand', lektionen=[
  dict(id='l11', titel='Drei Töne, ein Groove', schritte=[
   info('So sitzt die Hand', 'Setz dich so, dass die Unterarme waagerecht liegen. Halte die Finger rund. Sie haben Nummern: Der Daumen ist 1, der kleine Finger ist 5. Das gilt für beide Hände.', [60, 62, 64, 65, 67], [1, 2, 3, 4, 5]),
   info('Hier geht es los', 'Such das mittlere C: Es liegt direkt links neben einer Zweiergruppe schwarzer Tasten, ungefähr in der Mitte des Klaviers. Leg den rechten Daumen darauf, die anderen Finger auf die Tasten daneben.', [60, 62, 64], [1, 2, 3]),
   tasten('Finde C, D und E', [60, 62, 64], anzahl=8),
   spiel('drei-toene', 'ueben', 'R', tempo=80),
   spiel('drei-toene', 'vorspielen', 'R')]),
  dict(id='l12', titel='Fünf Finger, fünf Töne', schritte=[
   info('Zwei Tasten mehr', 'Jetzt kommen F und G dazu. Die Hand bleibt liegen, jeder Finger hat genau eine Taste.', [60, 62, 64, 65, 67], [1, 2, 3, 4, 5]),
   tasten('Finde F und G', [60, 64, 65, 67], anzahl=10),
   spiel('fuenf-toene', 'ueben', 'R'),
   spiel('erste-lichter', 'ueben', 'R'),
   spiel('erste-lichter', 'vorspielen', 'R')]),
  dict(id='l13', titel='Ode an die Freude', schritte=[
   info('Melodie mit fünf Fingern', 'Die Melodie braucht nur die fünf Tasten, die du schon kennst. Erst vier Takte, dann das Ganze mit Orchester.', [60, 62, 64, 65, 67], [1, 2, 3, 4, 5]),
   info('Fingersatz und Akkordsymbole', 'Die kleinen Zahlen sind der Fingersatz: Sie sagen, welcher Finger spielt, vom Daumen (1) bis zum kleinen Finger (5). Die Buchstaben darüber sind Akkordsymbole: Sie nennen die Harmonie, die zum Takt passt. Die spielt vorerst die Band. Beides kannst du beim Spielen oben rechts ausblenden.', song='ode-kurz', bis=1),
   spiel('ode-kurz', 'ueben', 'R', 0, 3),
   spiel('ode-kurz', 'ueben', 'R', 4, 7),
   spiel('ode-kurz', 'vorspielen', 'R', tempo=80),
   spiel('ode-kurz', 'vorspielen', 'R')]),
  dict(id='l14', titel='Achtel und Jingle Bells', schritte=[
   info('Doppelt so schnell', 'Zwei Achtel passen in einen Schlag. Zähl laut "eins und zwei und". Achtel sind an ihrem Balken zu erkennen.'),
   info('Wie lange eine Note klingt', 'Eine ganze Note dauert vier Schläge, eine halbe zwei, eine Viertel einen, eine Achtel einen halben. Ein Punkt hinter der Note macht sie um die Hälfte länger: Die Viertel mit Punkt dauert eineinhalb Schläge.', song='ode-kurz', von=2, bis=3),
   spiel('achtel', 'ueben', 'R', titel='Achtel im Anlauf, nur Viertel', toene=True),
   spiel('achtel', 'ueben', 'R'),
   spiel('achtel', 'vorspielen', 'R', tempo=80),
   spiel('jingle-bells', 'ueben', 'R'),
   spiel('jingle-bells', 'vorspielen', 'R', tempo=80)]),
  dict(id='l15', titel='When the Saints', schritte=[
   info('Pausen zählen mit', 'In "When the Saints" beginnt fast jede Zeile mit einer Pause auf der Eins. Zähle die Eins mit und steig auf der Zwei ein.'),
   spiel('saints', 'ueben', 'R', titel='When the Saints', tipp=''),
   spiel('saints', 'vorspielen', 'R', tempo=80, titel='When the Saints', tipp=''),
   spiel('largo', 'ueben', 'R', 0, 7, titel='Largo')]),
 ]),
 dict(titel='Die linke Hand', text='Bass, dann beide Hände', lektionen=[
  dict(id='l21', titel='Links findet ihren Platz', schritte=[
   info('Gespiegelt', 'Links liegt der kleine Finger auf dem C, eine Oktave unter dem mittleren C. Der Daumen liegt auf dem G.', [48, 50, 52, 53, 55], [5, 4, 3, 2, 1], 'L'),
   info('Zwei Schlüssel, zwei Hände', 'Oben steht der Violinschlüssel, meist für die rechte Hand. Sein Bogen umkreist die Linie des G. Unten steht der Bassschlüssel, meist für die linke Hand. Seine zwei Punkte zeigen die Linie des F. Das mittlere C liegt genau zwischen beiden Systemen.', hand='B', song='ode', bis=1),
   tasten('Finde C bis G', [48, 50, 52, 53, 55], 'L', 10),
   spiel('bass-links', 'ueben', 'L'),
   spiel('bass-links', 'vorspielen', 'L')]),
  dict(id='l22', titel='Hand in Hand', schritte=[
   info('Erst einzeln, dann zusammen', 'Du übst zuerst die rechte Hand, dann die linke, dann beide. Lies dabei von unten nach oben: Was untereinander steht, klingt gleichzeitig. Im Üben-Modus wartet die App, bis alle Tasten stimmen.'),
   spiel('hand-in-hand', 'ueben', 'R'),
   spiel('hand-in-hand', 'ueben', 'L'),
   spiel('hand-in-hand', 'ueben', 'B'),
   spiel('hand-in-hand', 'vorspielen', 'B', tempo=80)]),
  dict(id='l23', titel='Ode mit beiden Händen', schritte=[
   info('So übst du am besten', 'Den Anfang der rechten Hand kennst du schon, neu ist die linke. Spiel so langsam, dass keine Fehler passieren, denn auch Fehler prägen sich ein. Klappt eine Stelle dreimal hintereinander, mach das Tempo etwas höher. Zehn Minuten am Tag bringen mehr als eine Stunde am Sonntag.'),
   spiel('ode', 'ueben', 'L', 0, 7, tipp=''),
   spiel('ode', 'ueben', 'B', 0, 7, tipp=''),
   spiel('ode', 'ueben', 'B', 8, 15),
   spiel('ode', 'vorspielen', 'B', tempo=70)]),
 ]),
 dict(titel='Akkorde und Pop', text='Vier Griffe für die meisten Popsongs', lektionen=[
  dict(id='l31', titel='Vier Griffe', schritte=[
   info('Drei Tasten, ein Klang', 'Ein Akkord sind mehrere Töne auf einmal. Drück alle drei Tasten gleichzeitig, mit runden Fingern: 1, 3 und 5.', [60, 64, 67], [1, 3, 5]),
   info('Von Griff zu Griff', 'Von C-Dur zu a-Moll wandert nur der kleine Finger eine Taste nach rechts. Die Hand bleibt nah an den Tasten.', [60, 64, 69], [1, 2, 5]),
   info('C und Am: Dur und Moll', 'Der Buchstabe nennt den Grundton. Steht er allein, ist der Akkord Dur und klingt hell. Ein kleines m heißt Moll, das klingt dunkler. Der Unterschied ist eine einzige Taste: Zum mittleren Ton sind es vier Tasten bei Dur und drei bei Moll, die schwarzen mitgezählt.', song='akkorde-rechts', bis=2),
   spiel('akkorde-rechts', 'ueben', 'R'),
   spiel('akkorde-rechts', 'vorspielen', 'R')]),
  dict(id='l32', titel='Vier Akkorde', schritte=[
   info('Links der Grundton', 'Die linke Hand spielt nur den Ton, nach dem der Akkord heißt. Daumen auf C, dann G, A und F darunter.', [41, 43, 45, 48], [5, 4, 3, 1], 'L'),
   info('Warum gerade diese vier', 'C, G, Am und F gehören alle zur Tonart C-Dur, darum passen sie in jeder Reihenfolge zusammen. Unzählige Popsongs bestehen nur aus diesen vier Akkorden, oft in genau dieser Folge und nur in einer anderen Tonart.', hand='B', song='vier-akkorde', bis=3),
   spiel('vier-akkorde', 'ueben', 'L', tipp=''),
   spiel('vier-akkorde', 'ueben', 'B'),
   spiel('vier-akkorde', 'vorspielen', 'B')]),
  dict(id='l33', titel='Akkorde zerlegen', schritte=[
   info('Nacheinander statt gleichzeitig', 'Dieselben Griffe, aber Ton für Ton. Die Hand hält die Form, nur die Finger tippen.', [60, 64, 69], [1, 2, 5]),
   spiel('nachtzug', 'ueben', 'R', 0, 3, titel='Nachtzug, nur Viertel', toene=True),
   spiel('nachtzug', 'ueben', 'R', 0, 7),
   spiel('nachtzug', 'ueben', 'B'),
   spiel('nachtzug', 'vorspielen', 'B', tempo=80)]),
  dict(id='l34', titel='Weite', schritte=[
   info('Melodie mit Bass', 'Rechts wandert der Daumen auf das G. Links reicht ein Ton pro Takt.', [67, 69, 71, 72, 74], [1, 2, 3, 4, 5]),
   spiel('weite', 'ueben', 'R', tipp='Der Daumen liegt auf G.'),
   spiel('weite', 'ueben', 'B'),
   spiel('weite', 'vorspielen', 'B', tempo=80)]),
 ]),
 dict(titel='Neue Lagen', text='Mehr als fünf Tasten, schwarze Tasten', lektionen=[
  dict(id='l41', titel='Daumen untersetzen', schritte=[
   info('Mehr als fünf Tasten', 'Eine Tonleiter hat acht Töne, du hast fünf Finger. Nach dem dritten Finger schlüpft der Daumen unter der Hand durch auf das F.', [60, 62, 64, 65, 67, 69, 71, 72], [1, 2, 3, 1, 2, 3, 4, 5]),
   spiel('tonleiter', 'ueben', 'R'),
   spiel('tonleiter', 'vorspielen', 'R', tempo=80),
   spiel('schwanensee', 'ueben', 'R', 0, 7)]),
  dict(id='l42', titel='Schwarze Tasten', schritte=[
   info('Vorzeichen', 'Ein Kreuz macht den Ton einen Halbton höher, ein B einen Halbton tiefer. Steht es vorne in der Zeile, gilt es im ganzen Stück.', [66, 70]),
   info('Warum F-Dur ein B braucht', 'Jede Dur-Tonleiter hat dasselbe Muster aus ganzen und halben Schritten. Ab C passt es genau auf die weißen Tasten. Ab F muss der vierte Ton eine Taste tiefer liegen, aus H wird B. So bekommt jede Tonart ihre eigenen Vorzeichen.', [65, 67, 69, 70, 72, 74, 76, 77], [1, 2, 3, 4, 1, 2, 3, 4]),
   tasten('Finde Fis und B', [65, 66, 67, 69, 70], anzahl=10),
   spiel('aura-lee', 'ueben', 'R'),
   spiel('aura-lee', 'ueben', 'B'),
   spiel('aura-lee', 'vorspielen', 'B', tempo=70)]),
  dict(id='l43', titel='Im Dreivierteltakt', schritte=[
   info('Die zwei Zahlen am Anfang', 'Oben steht, wie viele Schläge ein Takt hat, unten, welche Note einen Schlag bekommt. Bei 3/4 sind es drei Viertel. Betont ist die Eins, wie beim Walzer: Eins, zwei, drei, eins, zwei, drei.', song='rising-sun', von=1, bis=2),
   spiel('amazing-grace', 'ueben', 'R'),
   spiel('amazing-grace', 'ueben', 'B'),
   spiel('amazing-grace', 'vorspielen', 'B', tempo=70),
   spiel('rising-sun', 'ueben', 'R', tipp=''),
   spiel('rising-sun', 'ueben', 'B'),
   spiel('rising-sun', 'vorspielen', 'B', tempo=70)]),
  dict(id='l44', titel='Tonleitern', schritte=[
   info('Das Muster der Dur-Tonleiter', 'Ein halber Schritt führt zur nächsten Taste, ein ganzer zur übernächsten, die schwarzen mitgezählt. Jede Dur-Tonleiter hat dieselbe Folge: Ganz, ganz, halb, ganz, ganz, ganz, halb. Der erste Ton gibt ihr den Namen.', [60, 62, 64, 65, 67, 69, 71, 72], [1, 2, 3, 1, 2, 3, 4, 5]),
   info('Die häufigsten Dur-Tonleitern', 'Es gibt zwölf, eine ab jeder Taste. Fünf Töne höher kommt ein Kreuz dazu, fünf Töne tiefer ein B.\nOhne Vorzeichen: C-Dur\nMit Kreuz: G-Dur (Fis), D-Dur (Fis, Cis), A-Dur (Fis, Cis, Gis)\nMit B: F-Dur (B), B-Dur (B, Es), Es-Dur (B, Es, As)'),
   spiel('tonleiter-g', 'ueben', 'R'),
   spiel('tonleiter-d', 'ueben', 'R'),
   spiel('tonleiter-f', 'ueben', 'R'),
   spiel('tonleiter-b', 'ueben', 'R'),
   info('Zu jedem Dur ein Moll', 'Beginnst du eine Dur-Tonleiter beim sechsten Ton, wird sie zur Moll-Tonleiter. Aus C-Dur wird so a-Moll, aus G-Dur e-Moll und aus B-Dur g-Moll. In vielen Stücken ist der siebte Ton in Moll einen halben Schritt höher, in a-Moll also Gis statt G.', [57, 59, 60, 62, 64, 65, 67, 69], [1, 2, 3, 1, 2, 3, 4, 5]),
   spiel('tonleiter-am', 'ueben', 'R')]),
 ]),
 dict(titel='Das Pedal', text='Töne verbinden und klingen lassen', lektionen=[
  dict(id='p1', titel='Klingen lassen', schritte=[
   info('Das Haltepedal', 'Solange du das Pedal trittst, klingen alle Töne nach, auch ohne Finger auf den Tasten. Die Ferse bleibt am Boden, der Ballen des rechten Fußes liegt auf dem Pedal.'),
   info('Pedal in den Noten', 'Unter den Noten steht eine Linie. Bei "Ped." trittst du das Pedal, am Haken lässt du es los.'),
   spiel('pedal-eins', 'ueben', 'R', pedal=True),
   spiel('pedal-eins', 'vorspielen', 'R', pedal=True)]),
  dict(id='p2', titel='Pedal wechseln', schritte=[
   info('Erst die Taste, dann der Fuß', 'Eine Zacke in der Linie heißt: Pedal wechseln. Drück den neuen Akkord, heb dabei den Fuß und tritt gleich wieder. So verbinden sich die Akkorde, ohne zu verschwimmen.'),
   spiel('pedal-wechsel', 'ueben', 'R', pedal=True),
   spiel('pedal-wechsel', 'ueben', 'B', pedal=True),
   spiel('pedal-wechsel', 'vorspielen', 'B', pedal=True),
   spiel('vier-akkorde', 'vorspielen', 'B', pedal=True)]),
  dict(id='p3', titel='Pedal im Stück', schritte=[
   info('Mit jedem neuen Bass', 'Zerlegte Akkorde werden mit Pedal zu einem großen Klang. Wechsle immer dann, wenn links ein neuer Ton kommt. Ab jetzt steht das Pedal auch in den Stücken. Ausschalten kannst du es dort oben rechts.'),
   spiel('nachtzug', 'ueben', 'B', pedal=True),
   spiel('nachtzug', 'vorspielen', 'B', tempo=80, pedal=True),
   spiel('gymnopedie', 'ueben', 'B', pedal=True),
   spiel('gymnopedie', 'vorspielen', 'B', tempo=80, pedal=True)]),
 ]),
 dict(titel='Große Stücke', text='Längere Stücke mit beiden Händen', lektionen=[
  dict(id='l51', titel='Kanon von Pachelbel', schritte=[
   spiel('kanon', 'ueben', 'L', 0, 3),
   spiel('kanon', 'ueben', 'B', 4, 11, pedal=True),
   spiel('kanon', 'ueben', 'B', 12, 24, pedal=True),
   spiel('kanon', 'vorspielen', 'B', tempo=70, pedal=True)]),
  dict(id='l52', titel='Für Elise', schritte=[
   info('Laut und leise', 'In gedruckten Noten steht p für leise (piano) und f für laut (forte), pp heißt sehr leise. So beginnt auch Für Elise. Lauter wird ein Ton nur, wenn die Taste schneller nach unten geht. Drücken nach dem Anschlag ändert nichts mehr.', song='elise', hand='R', bis=2),
   spiel('elise', 'ueben', 'R', 0, 8),
   spiel('elise', 'ueben', 'B', 0, 8, pedal=True),
   spiel('elise', 'ueben', 'B', 9, 21, pedal=True),
   spiel('elise', 'vorspielen', 'B', tempo=70, pedal=True)]),
  dict(id='l53', titel='Regen am Fenster', schritte=[
   spiel('regen-am-fenster', 'ueben', 'L', 0, 3, tipp=''),
   spiel('regen-am-fenster', 'ueben', 'B', 4, 11, pedal=True, tipp=''),
   spiel('regen-am-fenster', 'ueben', 'B', 12, 19, pedal=True, tipp=''),
   spiel('regen-am-fenster', 'vorspielen', 'B', tempo=70, pedal=True, tipp='')]),
  dict(id='l54', titel='Bachs Präludium', schritte=[
   spiel('praeludium', 'ueben', 'B', 0, 7, pedal=True, titel='Präludium in C'),
   spiel('praeludium', 'ueben', 'B', 8, 18, pedal=True, titel='Präludium in C'),
   spiel('praeludium', 'vorspielen', 'B', tempo=60, pedal=True, titel='Präludium in C')]),
 ]),
]
for i, k in enumerate(kurs):
    for j, l in enumerate(k['lektionen']):
        l['nummer'] = f'{i+1}.{j+1}'
json.dump(kurs, open(os.path.join(RES, 'kurs.json'), 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
print(sum(len(k['lektionen']) for k in kurs), 'Lektionen')
