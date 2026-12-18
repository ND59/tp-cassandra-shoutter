CREATE KEYSPACE shoutter
  WITH replication = {'class': 'NetworkTopologyStrategy', 'dc1': 3};

USE shoutter;

-- table des comptes
CREATE TABLE users (
  username text PRIMARY KEY,
  display_name text,
  hero_name text,
  publisher text,
  created_at timestamp
);

-- R1 : qui ce compte suit
CREATE TABLE following (
  username text,
  followed text,
  PRIMARY KEY ((username), followed)
);

-- R2 : qui suit ce compte
CREATE TABLE followers (
  username text,
  follower text,
  PRIMARY KEY ((username), follower)
);

-- R3 : shouts d'un compte pour un mois, du plus récent au plus ancien
CREATE TABLE shouts_by_user (
  username text,
  month text,
  shout_id timeuuid,
  body text,
  PRIMARY KEY ((username, month), shout_id)
) WITH CLUSTERING ORDER BY (shout_id DESC);
