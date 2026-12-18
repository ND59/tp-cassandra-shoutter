# Lab 02 Cassandra - Shoutter

Nadir El Moutaouakil (seul)

## Partie II - Prise en main

Mes requêtes :

```sql
CREATE TABLE users (
  username text PRIMARY KEY,
  display_name text,
  hero_name text,
  publisher text,
  created_at timestamp
);

SELECT * FROM users LIMIT 10;
SELECT * FROM users WHERE username = 'batman';
```

### Question 1

'dc1': 3 c'est le facteur de réplication : chaque ligne est copiée 3 fois dans le datacenter dc1, sur 3 nœuds différents.
Comme le cluster a seulement 3 nœuds, chaque nœud a une copie de tout. Donc batman est sur cass1, cass2 et cass3.

### Question 2

J'ai ajouté token(username) dans la requête :

```sql
SELECT token(username), username FROM users LIMIT 10;
```

```
 system.token(username) | username
------------------------+-----------
   -9222608018359801630 | daredevil
   -9218325675619970439 | fan_00993
   -9214012463885046068 | fan_04387
   -9208849024630354540 | fan_03202
```

Les tokens sont dans l'ordre croissant mais pas les noms. Le token c'est un hash du username, c'est lui qui décide sur quel nœud va la ligne. Cassandra parcourt les données dans l'ordre des tokens, donc les usernames sortent dans un ordre qui a l'air aléatoire. Le hash sert à bien répartir les comptes entre les nœuds.

### Question 3

Clé de partition : username
Clé primaire : username aussi

C'est la même colonne parce que la clé primaire n'a qu'une seule colonne, donc il n'y a pas de clé de clustering. Chaque tiroir contient une seule ligne (un compte par pseudo). Ça suffit parce qu'on cherche toujours un compte avec son pseudo.

## Partie III - Les surprises de CQL

Ma prédiction avant l'INSERT de Bob : je pensais avoir une erreur, comme en SQL quand la clé primaire existe déjà.

### Question 4

Il n'y a pas eu d'erreur et il y a une seule ligne :

| username | display_name | publisher |
|---|---|---|
| etudiant_1 | Bob | Master 1 |

Le nom d'Alice a été remplacé par celui de Bob. Par contre publisher est resté à "Master 1", parce que Bob n'a pas donné de publisher dans son INSERT, donc cette colonne n'a pas été modifiée. Au final on a un mélange des deux comptes.

### Question 5

C'est un upsert (update + insert). Si la ligne existe déjà, l'INSERT la modifie, sinon il la crée. Cassandra ne vérifie pas avant d'écrire, c'est la dernière écriture qui gagne.

### Question 6

[applied] = False. Chloé n'a pas eu le pseudo, la ligne n'a pas changé (Cassandra affiche la ligne existante avec Bob).

### Question 7

C'est une transaction légère : LWT (lightweight transaction). Elle utilise Paxos, les nœuds doivent se mettre d'accord avant d'écrire.

Il ne faut pas en mettre partout parce que c'est beaucoup plus lent qu'un INSERT normal (plusieurs allers-retours entre les nœuds au lieu d'un seul) et il faut que la majorité des nœuds soit en marche.

- utile : la création de compte, pour que deux personnes ne prennent pas le même pseudo
- inutile : poster un shout, le shout_id est un timeuuid donc il est forcément unique

### Question 8

En SQL l'INSERT est refusé avec une erreur de clé en double (duplicate key).

C'est moins cher parce qu'en SQL la base est sur un seul serveur, il suffit de regarder dans l'index de la clé primaire en local. Avec Cassandra il n'y a pas de maître et la donnée est sur 3 serveurs, donc pour être sûr que personne ne prend le pseudo en même temps, les nœuds doivent communiquer entre eux par le réseau.

### Question 9

Le TTL donne une durée de vie à une donnée (en secondes). Après ce temps elle est supprimée automatiquement.

Code SMS valable 10 min : TTL 600 (10 x 60).

Sans TTL il faudrait stocker une date d'expiration, vérifier dans l'appli à chaque fois si le code est encore valable, et faire un script qui supprime les vieux codes régulièrement.

Autre exemple pour Shoutter : des shouts qui disparaissent au bout de 24h comme des stories (TTL 86400).

### Question 10

| N° | Requête | Prédiction | Résultat | En SQL ? |
|---|---|---|---|---|
| 1 | WHERE username IN ('batman', 'storm') | passe | passe, 2 lignes | oui |
| 2 | WHERE publisher = 'Marvel Comics' | refusée | refusée : "Cannot execute this query as it might involve data filtering and thus may have unpredictable performance. If you want to execute this query despite the performance unpredictability, use ALLOW FILTERING" | oui |
| 3 | ORDER BY created_at DESC LIMIT 10 | passe | refusée : "ORDER BY is only supported when the partition key is restricted by an EQ or an IN." | oui |
| 4 | UPDATE ... WHERE publisher = 'DC Comics' | passe | refusée : "Some partition key parts are missing: username" | oui |

Je me suis trompé pour la 3 et la 4, je pensais que ça marchait comme en SQL.

Règle : Cassandra refuse toutes les requêtes qui ne donnent pas la clé de partition dans le WHERE (avec = ou IN), parce qu'il ne sait pas dans quelle partition aller chercher, et il ne peut trier qu'à l'intérieur d'une partition.

### Question 11

Si la table fait des milliards de lignes sur 100 serveurs, une requête sans la clé de partition (par exemple WHERE publisher) oblige à demander à tous les serveurs de lire toutes leurs données. Ce serait très lent et ça chargerait tout le cluster pour une seule requête. Pareil pour le ORDER BY : il faudrait récupérer et trier des milliards de lignes venant de 100 serveurs.

En SQL sur un seul serveur c'est possible. Cassandra préfère refuser pour que chaque requête ne touche que quelques nœuds et reste rapide même avec énormément de données. Si on a besoin d'une autre requête, on crée une autre table faite pour elle.

## Partie IV - Modéliser à partir des requêtes

### Question 12

| Table | Clé de partition | Clustering | PRIMARY KEY |
|---|---|---|---|
| following | username (celui qui suit) | followed | ((username), followed) |
| followers | username (celui qui est suivi) | follower | ((username), follower) |
| shouts_by_user | username et month | shout_id (du plus récent au plus ancien) | ((username, month), shout_id) avec CLUSTERING ORDER BY (shout_id DESC) |

Les CREATE TABLE sont dans schema.cql.

### Question 13

R1 :
```sql
SELECT followed FROM following WHERE username = 'storm';
```
Résultat : ben_10, flash_iii, shriek, wonder_man (4 comptes)

R2 :
```sql
SELECT count(*) FROM followers WHERE username = 'batman';
```
Résultat : 5006

R3 :
```sql
SELECT toTimestamp(shout_id), body FROM shouts_by_user
WHERE username = 'storm' AND month = '2026-12' LIMIT 20;
```
Résultat : 8 lignes, du 27/12 au 04/12

Il n'y a que 8 lignes parce que storm a posté seulement 8 shouts en décembre. Pour en afficher 20, l'appli doit aller chercher les 12 qui manquent dans le mois d'avant (2026-11), puis encore le mois d'avant si ça ne suffit pas. Il faut s'arrêter à un moment (par exemple au mois de création du compte), sinon pour un compte qui ne poste rien on chercherait à l'infini.

### Question 14

Il faut 2 écritures, une dans chaque table. Je les ai mises dans un BATCH pour que les deux soient faites ensemble :

```sql
BEGIN BATCH
  INSERT INTO following (username, followed) VALUES ('etudiant_1', 'storm');
  INSERT INTO followers (username, follower) VALUES ('storm', 'etudiant_1');
APPLY BATCH;
```

Vérification :

```sql
SELECT * FROM following WHERE username = 'etudiant_1';
SELECT * FROM followers WHERE username = 'storm' AND follower = 'etudiant_1';
```

J'ai bien une ligne dans chaque table.

On garde deux tables parce qu'il n'y a pas de jointure dans Cassandra et qu'on doit toujours donner la clé de partition. Dans following la partition c'est celui qui suit, donc pour trouver les followers de batman il faudrait chercher dans toutes les partitions (WHERE followed = 'batman', ce qui est refusé comme en 3.4). Dans followers la partition c'est batman, donc on lit une seule partition. On écrit 2 fois mais la lecture est rapide.

### Question 15

((month), shout_id) : il y a une seule partition par mois pour tout le site. Avec 1 million d'utilisateurs très actifs, tous les shouts du mois vont dans la même partition, donc sur les 3 mêmes nœuds. Ces nœuds sont surchargés pendant que les autres ne font rien, et la partition devient énorme. En plus on ne peut pas trouver les shouts de batman sans filtrer toute la partition.

((username), shout_id) : une partition par utilisateur, c'est mieux réparti. Mais pour les comptes très actifs la partition grossit à l'infini, car elle garde tous les shouts depuis le début.

((username, month), shout_id) est meilleure : il y a une partition par utilisateur et par mois, donc c'est bien réparti sur tous les nœuds et la taille d'une partition est limitée à un mois. Et R3 donne exactement username + month, donc on lit une seule partition qui est déjà triée.

### Question 16

Batman aurait 1 seul follower (le dernier chargé). Cassandra n'afficherait pas d'erreur.

Avec PRIMARY KEY (username) il y a un tiroir par compte suivi, mais une seule ligne possible dans chaque tiroir. Chaque nouveau follower de batman écrase le précédent (c'est l'upsert de la question 5). Le COPY afficherait quand même 14597 rows imported.

## Partie V - Arrêter des serveurs

### 5.1 Mes prédictions

| Nœuds arrêtés | ONE | QUORUM | ALL |
|---|---|---|---|
| Aucun | oui | oui | oui |
| cass3 | oui | oui | non |
| cass3 et cass2 | non | non | non |

### Question 17

Résultats réels :

| Nœuds arrêtés | ONE | QUORUM | ALL |
|---|---|---|---|
| Aucun | oui | oui | oui |
| cass3 | oui | oui | non (Cannot achieve consistency level ALL) |
| cass3 et cass2 | oui | non (Cannot achieve consistency level QUORUM) | non (Cannot achieve consistency level ALL) |

Je me suis trompé pour ONE avec 2 nœuds arrêtés. Je pensais que plus rien ne marcherait avec un seul nœud sur trois, mais comme il y a 3 copies, cass1 a toutes les données et ONE n'a besoin que d'une réponse.

Est-ce qu'on est sûr de lire la dernière valeur ? Non. On lit seulement la copie de cass1. Si une écriture avait été faite sur un autre nœud et que cass1 l'avait ratée, on lirait l'ancienne valeur sans le savoir. Pour être sûr il faut R + W > RF, et ici ONE + ONE = 2, ce n'est pas plus grand que 3.

### Question 18

L'INSERT simple marche : en ONE il suffit d'un nœud et cass1 est en marche.

L'INSERT avec IF NOT EXISTS échoue : "Cannot achieve consistency level SERIAL" (required_replicas 2, alive_replicas 1). Une LWT utilise Paxos et a besoin de la majorité des nœuds (2 sur 3), peu importe le niveau CONSISTENCY. Sinon deux nœuds séparés pourraient chacun accepter le même pseudo de leur côté.

### Question 19

(a) Fil d'actualité : ONE. Ce n'est pas grave si un shout apparaît avec un peu de retard, on veut surtout que ce soit rapide.

(b) Mot de passe qui vient d'être changé : QUORUM, sinon on risque de lire l'ancien mot de passe sur un nœud pas encore à jour. Le niveau en lecture ne suffit pas, il faut aussi écrire le nouveau mot de passe en QUORUM : 2 + 2 = 4 > 3, donc on lit forcément au moins un nœud qui a la nouvelle valeur.

(c) Nombre de j'aime : ONE. Si le nombre est un peu faux pendant quelques secondes ce n'est pas grave.
