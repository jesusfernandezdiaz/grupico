# Ventanicas

App nativa para macOS 15 o posterior. Agrupa ventanas de otras apps bajo una cabecera translúcida con pestañas.

## Ejecutar

Abre `ventanicas/ventanicas.xcodeproj` en Xcode o usa el botón **Run** de Codex. También puedes ejecutar `./script/build_and_run.sh`. La app compilada queda en `build/Build/Products/Debug/ventanicas.app`.

En el primer arranque, pulsa **Activar Accesibilidad** y habilita Ventanicas en **Ajustes del Sistema → Privacidad y seguridad → Accesibilidad**. La app detecta el permiso sin reiniciar. No necesita grabación de pantalla ni automatización de otras apps.

## Uso

1. Abre dos ventanas normales que se puedan mover y redimensionar.
2. Arrastra una por la barra de título y mantén **Control** al soltarla sobre la otra. También puedes pulsar Control después de comenzar el arrastre.
3. Las ventanas se agrupan directamente al soltar con Control, sin pedir confirmación.
4. Cambia de app con las pestañas: un clic muestra la ventana y activa su app para que reciba el teclado. Mueve el grupo arrastrando cualquier espacio libre de la cabecera, incluido el fondo del área de pestañas. Arrastrar una pestaña sigue reordenándola. Ajusta su anchura desde la cabecera o redimensiona la ventana activa por sus bordes; la cabecera y las demás ventanas siguen su posición y tamaño durante el gesto.
5. Añade ventanas sueltas con el mismo gesto sobre el contenido o la cabecera de la ventanica. Se incorporan directamente al soltarlas con Control, sin pedir confirmación.
6. Pulsa el botón derecho sobre una pestaña y elige **Liberar ventana** para sacarla de la ventanica sin cerrarla y recuperar su posición y tamaño originales. La **×** de la pestaña hace lo mismo. **Separar todas** libera todas sus ventanas sin cerrar las apps.
7. Las pestañas muestran el icono de la app y el título de su ventana, que se actualiza al cambiar de carpeta, proyecto o documento. Si la ventana no tiene título, se usa el nombre de la app. Pulsa el botón derecho y elige **Renombrar…** para poner un nombre propio. Guarda el nombre o pulsa **Cancelar** / Escape para descartarlo. Un nombre vacío recupera el título actual de la ventana. Los nombres personalizados duran durante la sesión y son independientes para cada ventana.
8. En el botón **Opciones** (···) de cada ventanica, elige **Elegir color…** para abrir el selector nativo de macOS. El color tiñe en directo la cabecera y todas sus pestañas manteniendo la transparencia y la distinción de la pestaña activa. Cada ventanica tiene su propio color durante la sesión; **Restablecer color** recupera el aspecto inicial.
9. Arrastra una pestaña, sin pulsar Control, sobre la barra de pestañas de la misma ventanica para reordenarla o sobre la de otra ventanica para trasladarla. Se mueve la pestaña real, sin crear una copia: las demás se apartan con una animación y abren un hueco de su anchura en el destino. Al soltar, se coloca en ese hueco. Escape o soltar fuera de las cabeceras cancela el movimiento y la devuelve al origen. Al acercarse al extremo de una tira con muchas pestañas, esta se desplaza para alcanzar las que no caben. Al trasladarla, la ventana real se ajusta al tamaño y posición del grupo de destino y queda seleccionada; conserva su nombre personalizado y adopta el color de ese grupo. Si el origen se queda sin pestañas, su cabecera se cierra sin cerrar la app.

Al maximizar o redimensionar una ventana, el grupo reserva 40 puntos de cabecera y 10 de separación dentro del área útil de su monitor, respetando la barra de menús y el Dock. Si hace falta, reduce también la altura de las ventanas para que el conjunto quepa por arriba y por abajo. Durante el gesto se sigue la ventana activa; la corrección de esa ventana se aplica cuando termina el movimiento o la animación. Las otras ventanas adoptan el mismo marco ajustado.

La app arranca sin agrupar ventanas, también cuando se activa el permiso de Accesibilidad.

Solo al pulsar **Agrupar apps en ventanicas**, en el menú del icono de la barra de macOS, se crea una ventanica por cada app con al menos dos ventanas compatibles en el espacio actual. Cada grupo toma el nombre de su app y conserva como seleccionada su ventana que estaba delante. Solo cuenta ventanas normales, no minimizadas y que permitan moverse y redimensionarse. Las ventanas de otros espacios quedan fuera. Si ya existe un grupo de esa app, añade las ventanas sueltas a él; conserva las agrupaciones mixtas creadas manualmente. Repetir la acción no duplica pestañas. La agrupación por apps no activa sucesivamente sus ventanas.

El menú también permite mostrar grupos, pausar el gesto y separar todas las ventanas. Cerrar la pantalla de inicio mantiene la app funcionando. Salir normalmente restaura las ventanas antes de terminar; si una app no responde, Ventanicas conserva el grupo para reintentar la restauración.

## Cómo funciona y límites

macOS no ofrece una API pública para incrustar las ventanas de otro proceso en un `NSWindow`. Ventanicas coordina las ventanas reales con [Accessibility / AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement): superpone las ventanas debajo de una cabecera y lleva la seleccionada al frente. Al desactivar una pestaña, su ventana queda debajo de las demás sin minimizarse. La ventana de Ventanicas ocupa únicamente la cabecera, sin superficie detrás de las apps ni bordes laterales o inferiores. No usa capturas ni réplicas de las apps.

- Cada pestaña representa una ventana concreta, incluso si hay varias de la misma app.
- Cambiar de pestaña no minimiza ventanas. Solo se minimiza el grupo cuando el usuario minimiza explícitamente la cabecera o la ventana activa.
- Las apps conservan su barra de título, sus tamaños mínimos y sus diálogos propios. Algunas apps pueden rechazar las operaciones de Accesibilidad.
- Solo hay un panel para la cabecera, de 40 puntos de altura, radio de 20 y con la misma anchura que las ventanas agrupadas. Las pestañas miden 28 puntos de alto, con 6 puntos de margen vertical y 8 en los extremos de la cabecera. La cabecera y sus pestañas tienen forma de píldora y quedan a 10 puntos de la parte superior de las ventanas. Su altura está fijada; no existe una ventana transparente del tamaño del grupo ni un fondo pasivo.
- En macOS 26 o posterior, el fondo de la cabecera usa Liquid Glass nativo de AppKit. Las pestañas y sus controles están dentro del contenido de primer plano de ese efecto, para que el cristal no los desenfoque. Las pestañas conservan el estilo de píldora anterior, con fondo más sólido en la activa, bordes sutiles y el tinte del grupo. En macOS 15, la cabecera conserva una alternativa con material translúcido. La superficie nativa que evita que los clics atraviesen el fondo se mantiene debajo del efecto.
- La cabecera conserva el material y el tinte, sin barra de título ni botones de semáforo. La píldora ocupa todo el panel, sin márgenes de área segura añadidos, para medir los 10 puntos desde su borde visible. Todo el fondo libre recibe clics y permite arrastrar el grupo; no hay un asa separada. Una superficie nativa translúcida evita que los clics atraviesen las zonas sin controles. No aparece en Mission Control ni en el ciclo de ventanas. La ordenación normal de macOS no puede cubrir las apps porque el panel no ocupa su espacio. Al activar una ventana del grupo, la cabecera se coloca detrás de las ventanas del grupo que están al frente y antes de la primera ventana ajena. Se comprueba el orden real antes de cambiarlo; no se activa ninguna app para reordenar la cabecera ni se reenvían clics.
- Pulsar el fondo de la cabecera trae sus ventanas al frente y activa la seleccionada una vez terminado el clic o el arrastre, para no interrumpir el movimiento cambiando de app a mitad del gesto. Cambiar de pestaña eleva solamente la ventana seleccionada, sin elevar sucesivamente las demás. La selección se procesa después del evento del botón y no se repite desde el temporizador de geometría.
- Los bordes y las esquinas de las apps mantienen el redimensionado nativo. Los avisos de Accesibilidad inician el seguimiento de la ventana activa: la cabecera y las demás ventanas acompañan su movimiento y redimensionado. Durante ese gesto no se escribe en la posición ni el tamaño de la ventana que está manipulando el usuario. Cambiar la anchura de la cabecera ajusta las apps conservando su altura.
- Para comparar el rendimiento, cada ventanica mantiene un ciclo continuo de 60 Hz desde su creación, también cuando está quieta. Se lee la geometría local de la cabecera, también en el modo de seguimiento de eventos de AppKit. No hay apagado automático por inactividad ni tolerancia adicional del temporizador. Se conserva la cola de sincronización para enviar a las apps los cambios de posición y tamaño sin bloquear la interfaz.
- El ciclo de geometría no ordena ventanas ni activa apps. Durante un movimiento nativo se lee la geometría de esa ventana desde WindowServer a 60 Hz; no se hacen dos consultas AX por fotograma. Los cambios de foco de Accesibilidad y la activación de apps actualizan la pestaña seleccionada sin volver a activar la ventana ni elevar las demás. También se revisa la cabecera al terminar un clic en otra app, incluso si su pestaña ya estaba seleccionada; esta detección es independiente del gesto Control + arrastrar. La comprobación de estado cada 0,75 segundos sigue detectando ventanas cerradas y minimizadas, y sirve de respaldo para apps que no emiten avisos. Las pausas necesarias para trasladar/restaurar ventanas y minimizar el grupo se conservan.
- Las respuestas de sincronización llevan una revisión para descartar resultados antiguos después de mover, cambiar o trasladar ventanas. Los observadores se retiran al liberar ventanas o cerrar el grupo.
- Mover la cabecera solo cambia posiciones; los tamaños solo se envían cuando cambian. Al terminar el gesto se comprueban los tamaños aceptados por las apps y se respeta el mayor tamaño mínimo, sin deshacer el redimensionado durante el arrastre.
- Se pueden crear varios grupos. La incorporación admite ventanas sueltas; la fusión de grupos completos no está implementada.
- Pantalla completa, Stage Manager y el movimiento entre Spaces no se coordinan en esta versión. Usa ventanas normales en el mismo escritorio.
- Los grupos duran durante la sesión; no se restauran al reiniciar la app.
- Mover pestañas entre grupos conserva la posición original guardada al agrupar la ventana por primera vez: **Liberar ventana** sigue recuperando esa posición. Si la app rechaza el traslado, la pestaña permanece en su grupo de origen.
- Al forzar la salida o ante un fallo del proceso no se ejecuta la restauración. Las ventanas siguen perteneciendo a sus apps y pueden recuperarse desde sus menús Ventana o el Dock.
- La app no está aislada con App Sandbox porque necesita controlar ventanas de otros procesos. Solo utiliza APIs públicas.

## Referencia de implementación

La integración de avisos de Accesibilidad, el seguimiento de movimientos nativos y la reconciliación del foco se han revisado tomando como referencia [Tabbed](https://github.com/zimengxiong/tabbed/tree/9481b628767921bd1af1b90c4d7448282c9757b6). La atribución y su licencia MIT se incluyen en [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) y en los recursos de la app. Ventanicas mantiene las pestañas inactivas debajo de las demás ventanas y utiliza APIs públicas.

## Validación

`./script/test.sh` comprueba conversión de coordenadas en varios monitores (incluidos monitores encima y a la izquierda), separación entre la cabecera y las apps, movimiento y anchura de la cabecera, límites de pantalla y distinción entre arrastrar/redimensionar.

También comprueba dónde colocar la cabecera cuando una ventana ajena se interpone, cuando varias ventanas del grupo están al frente y cuando otra app tiene el primer plano. Comprueba el orden de superposición al cambiar de pestaña, reseleccionarla, añadir ventanas y separarlas: la seleccionada queda al frente y la anterior al fondo del grupo, conservando todas las ventanas.

Las pruebas de sincronización comprueban que mover no produce escrituras de tamaño, que los marcos sin cambios no producen escrituras y que, al recibir 500 posiciones mientras la cola está ocupada, solo se conserva la última. También comprueban la pausa de la cola antes de restaurar ventanas.

Las comprobaciones de la tira de pestañas cubren anchuras variables, huecos sin solapamiento, cambios de posición al cruzar las pestañas vecinas y estabilidad del hueco con el ratón quieto.

`./script/test_window_panel.sh` abre y cierra ventanas temporales para comprobar que la cabecera no invade el espacio de las apps, la entrega de clics, la incapacidad del panel para tomar el foco y el cambio de anchura con altura fija.

`./script/build_and_run.sh --verify` compila, abre el bundle y comprueba que el proceso sigue activo. `--build` solo compila; `--debug` abre LLDB; `--logs` y `--telemetry` muestran el registro del proceso.

La interacción entre procesos requiere la prueba manual con Accesibilidad activada:

Las comprobaciones automatizadas no miden la fluidez visual de todas las apps. Estos casos requieren una comprobación manual con las apps concretas y Accesibilidad activada:

- Agrupar dos apps directamente al soltar con Control y comprobar que soltar sin Control no las agrupa.
- Arrancar con varias ventanas normales de Finder y otra app: no debe agruparlas hasta pulsar **Agrupar apps en ventanicas** en el menú del icono de la barra. Entonces debe aparecer una ventanica por app con varias ventanas del espacio actual. Las apps con una sola ventana y las ventanas de otros espacios o minimizadas deben quedar sin agrupar. Repetir el arranque sin permiso y concederlo: tampoco debe agrupar hasta pulsar la opción del menú.
- Repetir **Agrupar apps en ventanicas** desde el icono de la barra: no debe duplicar pestañas. Abrir otra ventana de una app ya agrupada y repetir: debe añadirse a su grupo. Probar también con dos ventanas superpuestas de igual tamaño y posición.
- Pulsar Control durante el arrastre y soltar Control antes de terminar.
- Tapar una cabecera con una ventana ajena y pulsar su ventana agrupada, incluyendo la pestaña que ya estaba seleccionada y dos ventanas de una misma app. La cabecera debe reaparecer detrás de las ventanas del grupo que están al frente, sin elevar las demás apps ni robar el foco. Repetir con la detección de Control + arrastrar desactivada.
- Cambiar repetidamente de pestaña, incluyendo dos ventanas de una misma app. Comprobar que la anterior queda debajo de las demás y no aparece minimizada en el Dock.
- Pulsar y arrastrar el fondo de la cabecera en varios puntos, incluyendo los huecos entre pestañas y los márgenes superior e inferior: debe activar o mover el grupo, sin pulsar la ventana de detrás ni el escritorio. Cancelar un arrastre de pestaña con Escape y repetir el clic en el fondo.
- Añadir una tercera ventana, mover y redimensionar la ventana activa desde sus propios bordes y comprobar que la cabecera y las otras ventanas la acompañan. Después arrastrar el fondo de la cabecera y comprobar que no hay rebotes.
- Maximizar una ventana del grupo o redimensionarla hasta el borde superior: la cabecera debe seguir visible, con 10 puntos de separación, y la parte inferior de las ventanas debe quedar dentro del área útil. Repetir en otro monitor y cambiar de pestaña después del ajuste; no debe continuar encogiendo ni oscilar.
- Activar otra ventana del grupo desde el menú Ventana de su app o con el atajo de macOS para cambiar de ventana; su pestaña debe seleccionarse sin robar el foco ni producir parpadeos.
- Arrastrar la primera pestaña hasta el final y devolverla al principio: debe verse una sola pestaña moviéndose y las demás deben abrirle hueco sin oscilar. Repetir con títulos de distinta longitud y una tira que necesite desplazarse.
- Cancelar un arrastre con Escape y soltar fuera de las cabeceras: se recupera el orden original y no queda ninguna pestaña flotante.
- Trasladar una pestaña a otro grupo, incluyendo la única pestaña del origen, y luego mover o liberar su ventana; la cabecera de origen no debe seguirla. Comprobar que conserva el nombre personalizado y que el destino aplica su color.
- Comprobar que los títulos y los botones de las pestañas quedan nítidos delante del cristal y que funcionan el cierre, el menú contextual y el arrastre del fondo de la cabecera.
- Separar una pestaña y cerrar la cabecera, comprobando la posición original.
- Cerrar una ventana o terminar una app agrupada; el resto del grupo debe seguir disponible.
- Minimizar/restaurar la cabecera y salir normalmente de Ventanicas.
- Repetir con otro monitor, una ventana con tamaño mínimo grande y un diálogo abierto.

El código se divide en modelos, estado compartido, servicios de Accesibilidad/gesto y vistas SwiftUI. `VentanicaWindowController` concentra las operaciones de AppKit sobre la cabecera.
