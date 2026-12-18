// FarmaSalud - Evaluación 3 - MongoDB
// Ejecutar:  mongosh "mongodb://localhost:27017" mongo/01_setup_y_crud.js
use("farmasalud");

// ---------- 1. Colecciones con validación de esquema ----------
db.createCollection("perfil_cliente", { validator: { $jsonSchema: {
  bsonType: "object", required: ["id_cliente", "rut", "nombre", "apellido"],
  properties: {
    id_cliente: { bsonType: ["int", "long", "double"] },
    rut: { bsonType: "string" }, nombre: { bsonType: "string" }, apellido: { bsonType: "string" },
    alergias: { bsonType: "array", items: { bsonType: "string" } },
    acepta_marketing: { bsonType: "bool" } } } } });

db.createCollection("ficha_producto", { validator: { $jsonSchema: {
  bsonType: "object", required: ["id_producto", "nombre"],
  properties: { id_producto: { bsonType: ["int", "long", "double"] },
                nombre: { bsonType: "string" }, requiere_receta: { bsonType: "bool" },
                etiquetas: { bsonType: "array" }, atributos: { bsonType: "object" } } } } });

db.createCollection("ventas_snapshot");
db.perfil_cliente.createIndex({ id_cliente: 1 }, { unique: true });
db.ficha_producto.createIndex({ id_producto: 1 }, { unique: true });
db.ventas_snapshot.createIndex({ id_venta: 1 }, { unique: true });
db.ventas_snapshot.createIndex({ "cliente.id_cliente": 1 });

// ---------- 2. CRUD manual (los ids deben existir en Oracle) ----------
// CREATE
db.perfil_cliente.insertOne({ id_cliente: 901, rut: "9.876.543-3", nombre: "Demo", apellido: "Mongo",
  contacto: { email: "demo@mail.cl", telefono: "+56900000000" }, alergias: ["aspirina"],
  acepta_marketing: false, interacciones: [], creado_en: new Date() });
db.ficha_producto.insertOne({ id_producto: 901, nombre: "Producto Demo", requiere_receta: false,
  etiquetas: ["demo"], atributos: { color: "azul" } });
// READ
printjson(db.perfil_cliente.find({ alergias: "aspirina" }, { _id: 0, nombre: 1, alergias: 1 }).toArray());
printjson(db.ficha_producto.find({ "atributos.color": "azul" }, { _id: 0 }).toArray());
// UPDATE
db.perfil_cliente.updateOne({ id_cliente: 901 },
  { $set: { "contacto.email": "nuevo@mail.cl" }, $addToSet: { alergias: "látex" },
    $push: { interacciones: { fecha: new Date(), canal: "web", nota: "Actualización" } } });
printjson(db.perfil_cliente.findOne({ id_cliente: 901 }, { _id: 0 }));
// DELETE
printjson(db.perfil_cliente.deleteOne({ id_cliente: 901 }));
printjson(db.ficha_producto.deleteOne({ id_producto: 901 }));

// ---------- 3. Reporte con aggregation (queda vacío hasta ejecutar la demo de Python) ----------
printjson(db.ventas_snapshot.aggregate([
  { $unwind: "$items" },
  { $group: { _id: "$items.nombre", unidades: { $sum: "$items.cantidad" }, monto: { $sum: "$items.subtotal" } } },
  { $sort: { monto: -1 } }]).toArray());
