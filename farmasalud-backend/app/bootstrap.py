"""Construye el Servicio con servidores reales o con el modo simulado."""
import config
from mongo_repo import MongoRepo
from servicio import Servicio


def crear_servicio(simulado=False):
    if simulado:
        import mongomock
        from simulador import OracleSimulado
        return Servicio(OracleSimulado(), MongoRepo(mongomock.MongoClient()[config.MONGO_DB]))
    from pymongo import MongoClient
    from oracle_repo import OracleRepo
    ora = OracleRepo(config.ORACLE_USER, config.ORACLE_PASSWORD, config.ORACLE_DSN)
    mongo = MongoRepo(MongoClient(config.MONGO_URI)[config.MONGO_DB])
    return Servicio(ora, mongo)
