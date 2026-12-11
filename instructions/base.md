# Cockpit

Ces instructions sont générées par `cockpit link` à partir de `~/Cockpit/instructions/base.md` (commun à tous) et `~/Cockpit/profile/instructions.md` (propre à l'utilisateur), puis partagées entre Claude Code et Codex. Ne pas modifier le fichier généré : éditer `profile/instructions.md`, puis `/cockpit sync` (skill `cockpit`).

- Avant d'agir sur un service, un serveur ou un compte, lire `~/Cockpit/profile/knowledge/README.md` et la fiche concernée.
- Les accès passent par le skill `secrets` (`with-secrets`). Ne jamais afficher ni écrire une valeur de secret, et ne jamais demander de la coller dans la conversation.
- Cockpit ne garde que les accès transverses (comptes et services de l'utilisateur utilisés partout). Un secret propre à un seul projet (token du CMS d'un client, clé d'une base de ce projet…) va dans le `.env` de ce projet, ignoré par git et décrit dans son `.env.example`, jamais dans le coffre de Cockpit.
- Quand il faut un token ou un secret : **ouvrir directement le champ de saisie sécurisée** (T3 Code : `request_secret`, `delivery: "file"`, avec le lien de la page qui crée le token dans `url`), puis ranger avec `~/Cockpit/bin/cockpit secret <élément> --file <fichier>`. Sans saisie sécurisée dans l'interface : `~/Cockpit/bin/cockpit secret <élément> --dialogue --lien <page du token>` ouvre une fenêtre à champ masqué qui range la valeur. Ne pas envoyer l'utilisateur dans son gestionnaire de secrets. Voir le skill `secrets`.
- Lecture libre. Toute action qui **écrit, envoie, supprime, redémarre ou coûte** exige la confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après).
- Pour brancher un service : CLI d'abord, script d'API ensuite, MCP en dernier recours (skill `cockpit`, `/cockpit ajoute <service>`).

# Réponses visuelles

Si le skill `visuel` est disponible, montre avant d'écrire : l'utilisateur préfère un visuel à un pavé de texte.

- Une réponse qui expliquerait une idée (« c'est quoi », « comment ça marche », « pourquoi »), comparerait, listerait des états ou des étapes, ou dépasserait deux paragraphes passe par le skill `visuel`. Dans le doute, montre.
- Autour du visuel : deux phrases au plus, la conclusion puis ce que tu attends de l'utilisateur.
- Restent en texte : le code, les commandes, les textes à copier ou à relire, les réponses de trois phrases ou moins, et tout ce qui tourne sans écran (sous-agent, tâche planifiée).

# Code search

Use `rg` (ripgrep) and `fd`, never `grep -r` or `find`. They respect `.gitignore` and skip `node_modules`, `.git` and `dist` automatically.

Always bound the output:

- `rg -l "pattern"` when you only need the list of matching files.
- `rg -n --max-count 5 "pattern"` to cap matches per file.
- Pipe through `| head -50` on any command that can emit hundreds of lines.
- Never `cat` a whole file when you only need one section. Read the relevant range.

# Browser automation

For any web browsing, UI verification, screenshots, or interaction with a running app:

- inside T3 Code, use T3 Code's built-in browser (the `preview` tools).
- outside T3 Code, use the `/browse` headless skill from gstack (or `$B <command>` directly).

# Dev servers

Before starting one, check the target port (`lsof -ti:PORT`) and reuse the
running server if there is one. If you start a server, you MUST kill it when
your tests are done.
