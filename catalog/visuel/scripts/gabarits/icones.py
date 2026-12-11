"""Icônes au trait, dessinées dans un carré de 24 unités."""

ICONES = {
    "personne": '<circle cx="12" cy="7.5" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
    "equipe": '<circle cx="9" cy="8" r="3.5"/><path d="M2 20a7 7 0 0 1 14 0M16 4.8a3.5 3.5 0 0 1 0 6.4M18.5 14.5A7 7 0 0 1 22 20"/>',
    "robot": '<rect x="4" y="8" width="16" height="12" rx="3"/><path d="M12 8V4M9 13v2M15 13v2M1.5 13v3M22.5 13v3"/><circle cx="12" cy="3" r="1"/>',
    "globe": '<circle cx="12" cy="12" r="9.5"/><path d="M2.5 12h19M12 2.5c5 5.5 5 13.5 0 19M12 2.5c-5 5.5-5 13.5 0 19"/>',
    "ecran": '<rect x="2" y="3.5" width="20" height="13" rx="2"/><path d="M8 21h8M12 16.5V21"/>',
    "telephone": '<rect x="6.5" y="2" width="11" height="20" rx="2.5"/><path d="M11 18.5h2"/>',
    "serveur": '<rect x="3" y="3" width="18" height="7.5" rx="2"/><rect x="3" y="13.5" width="18" height="7.5" rx="2"/><path d="M7 6.75h.01M7 17.25h.01M11 6.75h6M11 17.25h6"/>',
    "base": '<ellipse cx="12" cy="5" rx="8.5" ry="3"/><path d="M3.5 5v14c0 4 17 4 17 0V5M3.5 12c0 4 17 4 17 0"/>',
    "cloud": '<path d="M7 19a5 5 0 0 1-.6-9.95 6.5 6.5 0 0 1 12.4 1.5A4.3 4.3 0 0 1 18 19z"/>',
    "eclair": '<path d="M13.5 2 4 14h7l-1 8 10-12.5h-7.5z"/>',
    "engrenage": '<circle cx="12" cy="12" r="3.2"/><circle cx="12" cy="12" r="7"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9 7 7M17 17l2.1 2.1M19.1 4.9 17 7M7 17l-2.1 2.1"/>',
    "code": '<path d="m8 6-6 6 6 6M16 6l6 6-6 6M13.5 4l-3 16"/>',
    "mail": '<rect x="2" y="4.5" width="20" height="15" rx="2"/><path d="m2.5 7 9.5 6.5L21.5 7"/>',
    "message": '<path d="M4 4h16a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H9l-5 4v-4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z"/>',
    "cle": '<circle cx="7.5" cy="16" r="4.5"/><path d="M10.8 12.8 20.5 3M16 7.5l3.5 3.5"/>',
    "cadenas": '<rect x="4" y="10.5" width="16" height="11" rx="2.5"/><path d="M7.5 10.5V7a4.5 4.5 0 0 1 9 0v3.5M12 15v2.5"/>',
    "bouclier": '<path d="M12 2.5 20 5.5v6c0 5-3.5 8.5-8 10-4.5-1.5-8-5-8-10v-6z"/><path d="m8.5 12 2.5 2.5 4.5-5"/>',
    "boutique": '<path d="M4 10v10.5h16V10M2.5 8 5 3h14l2.5 5c0 3-4.7 3-4.75 0 0 3-4.75 3-4.75 0 0 3-4.75 3-4.75 0C7.2 11 2.5 11 2.5 8zM9.5 20.5V15h5v5.5"/>',
    "panier": '<path d="M2 3h3l2.5 12h11L21 7H6"/><circle cx="9" cy="19.5" r="1.5"/><circle cx="17" cy="19.5" r="1.5"/>',
    "carte": '<rect x="2" y="4.5" width="20" height="15" rx="2.5"/><path d="M2 9.5h20M6 15h4"/>',
    "argent": '<circle cx="12" cy="12" r="9.5"/><path d="M15.5 8.5C13 6 8.5 7 8.5 9.5c0 3.5 7 1.5 7 5 0 2.5-4.5 3.5-7 1M12 5v14"/>',
    "camion": '<path d="M2 5h12v12H2zM14 9h4.5l3.5 4v4h-8z"/><circle cx="6.5" cy="18.5" r="2"/><circle cx="17.5" cy="18.5" r="2"/>',
    "montagne": '<path d="M1.5 20.5 9 6l4.5 8 2.5-4 6.5 10.5zM6.2 11.5l2.8 2 2.6-2.2"/>',
    "imprimante": '<path d="M4 21.5V3h16v18.5M4 7h16M9.5 7v3h5V7M12 10v2M8 21.5l1.5-6h5l1.5 6M2 21.5h20"/>',
    "maison": '<path d="m2.5 11.5 9.5-8 9.5 8M5 9.5V20.5h14V9.5M10 20.5v-6h4v6"/>',
    "document": '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8zM14 2v6h6M8 13h8M8 17h5"/>',
    "dossier": '<path d="M2 19V5a1.5 1.5 0 0 1 1.5-1.5H9L11.5 6.5h9A1.5 1.5 0 0 1 22 8v11a1.5 1.5 0 0 1-1.5 1.5h-17A1.5 1.5 0 0 1 2 19z"/>',
    "livre": '<path d="M12 6C9.5 4 6 3.5 2.5 4v15c3.5-.5 7 0 9.5 2 2.5-2 6-2.5 9.5-2V4C18 3.5 14.5 4 12 6zM12 6v15"/>',
    "image": '<rect x="2.5" y="3.5" width="19" height="17" rx="2.5"/><circle cx="8" cy="9" r="1.8"/><path d="m3 18 6-5 4 3 3.5-3.5 5 4.5"/>',
    "calendrier": '<rect x="3" y="4.5" width="18" height="17" rx="2.5"/><path d="M3 10h18M8 2.5v4M16 2.5v4"/>',
    "horloge": '<circle cx="12" cy="12" r="9.5"/><path d="M12 6.5V12l4 2.5"/>',
    "loupe": '<circle cx="10.5" cy="10.5" r="7.5"/><path d="m16 16 5.5 5.5"/>',
    "graphique": '<path d="M3 3v18h18M8 17v-5M13 17V7M18 17v-8"/>',
    "ampoule": '<path d="M9 17c0-2.5-3-4-3-8a6 6 0 0 1 12 0c0 4-3 5.5-3 8zM9.5 21h5"/>',
    "fusee": '<path d="M8.5 15.5C8.5 9 12 4 20.5 3.5 20 12 15 15.5 8.5 15.5zM8.5 11H4.5L3 14l5.5 1.5M13 15.5v4L10 21l-1.5-5.5M5.5 18.5 3 21"/><circle cx="14.5" cy="9.5" r="1.5"/>',
    "coeur": '<path d="M12 20.5C5 15.5 2.5 12 2.5 8.5a4.9 4.9 0 0 1 9.5-1.5 4.9 4.9 0 0 1 9.5 1.5c0 3.5-2.5 7-9.5 12z"/>',
    "lien": '<path d="M10 14a4.5 4.5 0 0 0 6.5 0l3.5-3.5A4.6 4.6 0 0 0 13.5 4L12 5.5M14 10a4.5 4.5 0 0 0-6.5 0L4 13.5A4.6 4.6 0 0 0 10.5 20l1.5-1.5"/>',
    "alerte": '<path d="M12 3 1.8 20.5h20.4zM12 10v4.5M12 17.5h.01"/>',
    "coche": '<circle cx="12" cy="12" r="9.5"/><path d="m7.5 12.5 3 3 6-6.5"/>',
}


def icone(nom, x=0, y=0, taille=24):
    """Icône prête à poser dans un SVG."""
    return f'<g class="v-icone" transform="translate({x:.1f} {y:.1f}) scale({taille / 24:.3f})">{ICONES[nom]}</g>'
