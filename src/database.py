"""Database setup file."""

import configparser
import logging
import psycopg2
import sys


def connect(host, user, password, dbname):
    """Return a database connection."""
    return psycopg2.connect(
        f"dbname={dbname} user={user} password={password} host={host}"
    )


def make_logger(filename):
    """Create logger."""
    logger = logging.getLogger()
    logger.setLevel(logging.INFO)
    handler = (
        logging.StreamHandler(sys.stdout)
        if filename == "stdout"
        else logging.FileHandler(filename)
    )
    formatter = logging.Formatter("%(levelname)s: %(message)s")
    handler.setFormatter(formatter)
    logger.handlers.clear()
    logger.addHandler(handler)
    if filename != "stdout":
        print(f"Logging to {filename}")
    logger.info(f"Logging to {filename}")
    return logger


def make_connection_data():
    """Create connection data."""
    inifile = "../microexpressions.ini"
    conf = configparser.ConfigParser()
    conf.read(inifile)

    if not conf.sections():
        raise Exception(f"Failed to read file {inifile}")

    host = None
    user = None
    password = None
    dbname = None
    for key, item in conf.items("postgresql"):
        if key == "host":
            host = item
        if key == "user":
            user = item
        if key == "password":
            password = item
        if key == "dbname":
            dbname = item

    filename = conf["logging"]["file"]

    data = {
        "config": conf,
        "conn": connect(host, user, password, dbname),
        "logger": make_logger(filename),
    }

    return data


def create_database_if_not_exists(data):
    """Create database if not exists."""
    cur = data["conn"].cursor()
    dbname = data["config"]["postgresql"]["dbname"]
    user = data["config"]["postgresql"]["user"]
    cur.execute(f"SELECT datname FROM pg_catalog.pg_database WHERE datname='{dbname}';")
    if not cur.fetchone():
        cur.execute(
            f"CREATE DATABASE {dbname} WITH OWNER = {user} "
            + "ENCODING = 'UTF8' LOCALE = 'English_United States.1252' "
            + "CONNECTION LIMIT = -1;"
        )
        cur.execute(f"COMMENT ON DATABASE {dbname} IS 'Microexpressions database.';")
    else:
        data["logger"].info(f"Database {dbname} already exists. Skipping creation.")

    cur.close()


def create_source_tables_if_not_exist(data):
    """Create source tables if not exist."""
    user = data["config"]["postgresql"]["user"]
    for year in [22, 24]:
        section = f"sources{year}"
        for source in data["config"][section]:
            csvfile = f"{data['config'][section][source]}"
            with open(csvfile, "r") as fh:
                headers = fh.readline().strip().split(",")
                field_defs = '"' + '" TEXT, "'.join(headers) + '" TEXT'
                cur = data["conn"].cursor()
                cur.execute(
                    f"CREATE SCHEMA IF NOT EXISTS exp{year} AUTHORIZATION {user};"
                )
                cur.execute(
                    f"CREATE TABLE IF NOT EXISTS exp{year}.source_{source} ({field_defs});"
                )
                cur.copy_expert(
                    f"COPY exp{year}.source_{source} FROM STDIN WITH CSV HEADER DELIMITER AS ','",
                    fh,
                )
                data["conn"].commit()
                cur.close()


def execute_sql_file(data, sqlfile):
    """Execute SQL file."""
    print(f"Executing {sqlfile}")
    cur = data["conn"].cursor()
    with open(sqlfile, "r") as fh:
        sql = fh.read()
        cur.execute(sql)
        data["conn"].commit()
    cur.close()


def create_schema_if_not_exists(data):
    """Create schema if not exists."""
    ddlfiles = ["../sql/exp22-create.sql", "../sql/exp24-create.sql"]
    for ddlfile in ddlfiles:
        execute_sql_file(data, ddlfile)


if __name__ == "__main__":
    data = make_connection_data()
    create_database_if_not_exists(data)
    create_source_tables_if_not_exist(data)
    create_schema_if_not_exists(data)
