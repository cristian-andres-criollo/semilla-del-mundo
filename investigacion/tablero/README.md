# Tablero de avance

Página (HTML, CSS y JS, sin dependencias) con dos vistas:

- **Jornada**: Gantt del día por horas, sprint de hoy (por hacer, en curso, en pruebas, hecho), quemado de puntos,
  pruebas y commits de la jornada.
- **Proyecto**: Gantt por sprints y áreas, tablero del proyecto, velocidad por sprint, avance por área,
  arquitectura y CI del último commit.

Todos los datos están en `datos.json`; la página lo vuelve a leer cada minuto. Para verlo en local:

    cd investigacion/tablero && python3 -m http.server 8000   # y abrir http://localhost:8000/tablero.html
