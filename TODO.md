# TODO

## Router di Moodle (Moodle >= 5.1)

Moodle 5.3 segnala che il router non è configurato. La voce è facoltativa:
Moodle funziona comunque, con indirizzi che contengono `/r.php/`.

- **Primo tentativo, annullato** (commit `6ec985b`, 2026-12-24): `FallbackResource
  /r.php` nel blocco `<Directory>` di `moodle.conf` e `$CFG->routerconfigured =
  true` in `config.php`. Apache mandava a `r.php` anche gli indirizzi delle
  cartelle, quindi la pagina iniziale `/` e `/my/` rispondevano 404.
- **Da fare:** trovare una configurazione che lasci a `index.php` le cartelle
  esistenti e mandi a `r.php` solo gli indirizzi inesistenti.
- **Prove necessarie prima di pubblicare:** `/`, `/my/`, `/admin/`, una pagina di
  corso, i file serviti da `pluginfile.php` e i cinque indirizzi del controllo di
  Moodle (`core\check\environment\router`), con accesso eseguito e no, su
  un'installazione reale. Il test del primo tentativo non controllava `/`.
- **Limite noto:** con un certificato autofirmato il controllo di Moodle può
  segnalare ancora un errore, perché verifica il certificato.

## mod_security

`mod_security2` è caricato, ma senza configurazione né regole: non filtra nulla.
Arriva così dalla base LAMP di TurnKey, che installa il modulo ma non
`modsecurity-crs`.

- **Solo rilevamento:** non blocca gli attacchi, li registra. Il log predefinito
  include il corpo delle richieste segnalate, che può contenere password.
- **Blocco attivo:** CRS 3.3.7 non ha esclusioni per Moodle, quindi sono
  probabili falsi positivi su editor, quiz e importazioni. Il limite predefinito
  di 12,5 MB respingerebbe gli upload e i ripristini di corsi più grandi.
- **Da decidere:** lasciare il modulo com'è, disattivarlo, oppure preparare
  regole ed esclusioni e proporle a TurnKey.
