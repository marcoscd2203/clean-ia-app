# Pendientes de Clean IA App

Actualizado el **14/12/2026**. Versión publicada: **2.1.1**. El contexto general está en [`TRASPASO.md`](TRASPASO.md).

## 1. Bugs

### GRAVE: la cuarentena pierde elementos (sin arreglar, está en la 2.1.1)

- **Qué pasa:** con dos o más elementos, el índice `cuarentena.json` solo conserva bien el último. Los demás archivos
  siguen en disco, pero la app no los muestra, no los restaura y no los borra al vencer.
- **Causa:** `Get-Quarantine` (`Codigo fuente\Motor.ps1`, línea 968) recibe de `Read-Json` la lista como un solo objeto.
  Al agregar otro elemento, la lista anterior se guarda anidada como `{ value, Count }`.
- **Caso real:** el 13/12 a las 16:16 entraron 4 instaladores; a las 16:17 el índice quedó vacío con un solo borrado
  registrado.
- **Arreglo propuesto:** probado en una copia temporal con 4 elementos (agregar y borrar). Falta probar restaurar.

  ```powershell
  function Get-Quarantine { $data = Read-Json $quarantineFile @(); @($data) | Where-Object { $_ } }
  ```

- **Para cerrarlo:**
  - [ ] Aplicar el arreglo.
  - [ ] Recuperar índices ya dañados (entradas con `value` y `Count`).
  - [ ] Decidir qué hacer con carpetas huérfanas de la cuarentena que no figuran en el índice.
  - [ ] Agregar pruebas de agregar, restaurar, borrar y vencer con varios elementos. Hoy no hay ninguna.
  - [ ] Publicar la versión nueva, cuando el usuario lo pida.
- **Mientras tanto:** no mandar más de un elemento a la cuarentena.

### Sin reproducir

- «Al elegir una unidad distinta de C:, los orígenes de caché aparecen vacíos». Falta que el usuario diga en qué
  pantalla lo vio.

## 2. Repo local

- [ ] `D:\Clean App`: el `main` local está en la 1.0.0, 12 commits atrás, y sus archivos figuran como borrados.
- [ ] `D:\Clean App\.git` pertenece a otro usuario de Windows y git se niega a trabajar en esa carpeta
  («dubious ownership»).
- [ ] Queda registrado el worktree `project-review-808b0f`, cuya carpeta ya no existe.
- [ ] Hay dos ramas ya fusionadas: `claude/project-review-808b0f` y `claude/project-status-check-0de100`. La segunda
  es la carpeta de trabajo actual: no borrarla sin mover antes lo que no esté en git.

## 3. Pruebas sin hacer

- [ ] Pantallas del asistente de Inno Setup y el aviso que ofrece quitar la versión MSI.
- [ ] Actualizar desde la 1.0 (MSI).
- [ ] Actualización automática por MSI de punta a punta.
- [ ] Piloto automático con el paso del tiempo: pronóstico, espera por inactividad, no molestar y resumen mensual.
- [ ] Compactar discos de WSL o Docker (en esta PC no hay).
- [ ] Atajo Ctrl+Alt+L con la app corriendo.
- [ ] Correr las pruebas en esta PC: falta Pester 5. En GitHub Actions pasan.

## 4. Depende del usuario

- [ ] Certificado de firma de código, en los secretos `FIRMA_PFX_BASE64` y `FIRMA_CLAVE` del repo. Sin él, los
  instaladores salen sin firmar.

## 5. Terminado

- 14/12/2026: revisión general del proyecto y creación de `TRASPASO.md` y `PENDIENTES.md`.
- 13/12/2026: arreglado en la 2.1.1 el actualizador, que no instalaba si la app se abría desde PowerShell 7.
