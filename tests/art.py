"""Make original landscape fixtures for the offscreen gallery, never installed."""
import math
import random
import subprocess


def landscapes(folder):
    styles = {
        "Afterglow": "36254e eb7861 fbd681 b94952 592645 241731",
        "Blue Hour": "141836 419bcc f7fad9 274580 132c62 0d1436",
        "Copper Ridge": "dfb88d ffdd9e fff2cf ce633c 8e3625 3c252a",
        "Dune Signal": "902d2a f0a654 ffe8a2 c65523 7d2824 351923",
        "Evergreen": "607f76 cfd7aa fff2c6 57897c 255850 10302e",
        "First Light": "876b95 ffd3b7 fff6cc b26d83 704767 362e4d",
        "Glass Harbor": "77bbbf ffdda8 ffe5b7 479eac 19687c 113449",
        "High Country": "1b5073 e6bd90 ffb467 737984 334461 132239",
        "Moonrise": "090d23 7357a4 e5ccfc 343374 272057 110f2f",
        "Northbound": "113753 a3e4dc f9f7cc 58a1a6 367281 163747",
        "Rose Valley": "c04b61 ffb69d fff0aa bd5864 772944 3a182e",
        "Winter Lake": "658fae ebedce ffffd8 86b5c6 456a88 202e53",
    }
    for i, (name, colors) in enumerate(styles.items()):
        rng = random.Random(i)
        a, b, sun, *layers = colors.split()
        x = rng.randrange(180, 815)
        y = rng.randrange(115, 255)
        svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="720" viewBox="0 0 960 540">
        <linearGradient id="sky" x2="0" y2="1"><stop stop-color="#{a}"/><stop offset=".65" stop-color="#{b}"/></linearGradient>
        <rect width="960" height="540" fill="url(#sky)"/>
        <circle cx="{x}" cy="{y}" r="{rng.randrange(45,116)}" fill="#{sun}"/>"""
        for _ in range(140):
            svg += f'<circle cx="{rng.randrange(960)}" cy="{rng.randrange(285)}" r="{rng.random()*1.5}" opacity=".65" fill="#{sun}"/>'
        for j, color in enumerate(layers):
            h = 270 + j*85
            phase = rng.random()*6
            points = []
            for k in range(0,961,4):
                height = h + 70*math.sin(k/136+phase) + 22*math.sin(k/51+phase)
                if i % 3:
                    height += 9*math.sin(k/16)+rng.randrange(10)
                points.append(f"{k},{int(height)}")
                if j == 2 and i % 3 and rng.random() > .45:
                    tree = int(height)-rng.randrange(18,110)
                    svg += f'<path d="M{k-13},{height+24} L{k},{tree} L{k+13},{height+24}Z" fill="#{color}"/>'
            svg += f'<polygon points="0,540 {" ".join(points)} 960,540" fill="#{color}"/>'
        png = subprocess.check_output(["rsvg-convert"], input=(svg+"</svg>").encode())
        if i in (1, 4, 8):
            subprocess.run(["ffmpeg", "-loglevel", "error", "-i", "pipe:0", "-f", "lavfi", "-i",
                            "sine=frequency=220:duration=3", "-af", "volume=0.1", "-vf",
                            "zoompan=z='1+on*0.001':d=90:s=1280x720:fps=30", "-pix_fmt", "yuv420p",
                            folder / (name+".mp4")], input=png, check=True)
        else:
            (folder / (name+".png")).write_bytes(png)
