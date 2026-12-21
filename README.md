# Grupico

App nativa para macOS 15 o posterior. Agrupa ventanas de otras apps bajo una cabecera translúcida con pestañas.

## Ejecutar

Abre `grupico/grupico.xcodeproj` en Xcode o usa el botón **Run** de Codex. También puedes ejecutar `./script/build_and_run.sh`. La app compilada queda en `build/Build/Products/Debug/grupico.app`.

En el primer arranque, pulsa **Activar Accesibilidad** y habilita Grupico en **Ajustes del Sistema → Privacidad y seguridad → Accesibilidad**. La app detecta el permiso sin reiniciar. No necesita grabación de pantalla ni automatización de otras apps.

## Uso

1. Abre dos ventanas normales que se puedan mover y redimensionar.
2. Arrastra una por la barra de título y mantén **Control** al soltarla sobre la otra. También puedes pulsar Control después de comenzar el arrastre.
3. Las ventanas se agrupan directamente al soltar con Control, sin pedir confirmación.
4. Cambia de app con las pestañas: un clic muestra la ventana y activa su app para que reciba el teclado. Mueve o redimensiona la ventana activa para ajustar todo el grupo. Arrastra una pestaña para reordenarla.
5. Añade ventanas sueltas con el mismo gesto sobre el contenido o la cabecera del grupo. Se incorporan directamente al soltarlas con Control, sin pedir confirmación.
6. Pulsa el botón derecho sobre una pestaña y elige **Liberar ventana** para sacarla del grupo sin cerrarla y recuperar su posición y tamaño originales. La **×** de la pestaña hace lo mismo. **Separar todas** libera todas sus ventanas sin cerrar las apps.
7. Las pestañas muestran el icono de la app y el título de su ventana, que se actualiza al cambiar de carpeta, proyecto o documento. Si la ventana no tiene título, se usa el nombre de la app. Haz doble clic sobre una pestaña para editar su nombre directamente en la cabecera; el texto actual queda seleccionado. **Intro**, **Tabulador** o un clic fuera guardan el nombre; **Escape** descarta los cambios. **Renombrar…**, en el menú contextual, abre el mismo campo sin mostrar un diálogo. Un nombre vacío recupera el título actual de la ventana. Los nombres personalizados duran durante la sesión y son independientes para cada ventana.
8. Haz clic derecho sobre una pestaña y elige **Color de la pestaña…** o **Grupo → Elegir color…**. El color individual se conserva al mover la pestaña y tiene prioridad hasta que selecciones **Usar color del grupo**. **Grupo → Restablecer color** quita el tinte común. Los colores duran toda la sesión.
9. Arrastra una pestaña, sin pulsar Control, sobre la barra de pestañas del mismo grupo para reordenarla o sobre la de otro grupo para trasladarla. Se mueve la pestaña real, sin crear una copia: las demás se apartan con una animación y abren un hueco de su anchura en el destino. Al soltar, se coloca en ese hueco. Escape o soltar fuera de las cabeceras cancela el movimiento y la devuelve al origen. Al acercarse al extremo de una tira con muchas pestañas, esta se desplaza para alcanzar las que no caben. Al trasladarla, la ventana real se ajusta al tamaño y posición del grupo de destino y queda seleccionada; conserva su nombre personalizado y adopta el color de ese grupo. Si el origen se queda sin pestañas, su cabecera se cierra sin cerrar la app.

Al maximizar o redimensionar una ventana, el grupo reserva 28 puntos de cabecera sin separación dentro del área útil de su monitor, respetando la barra de menús y el Dock. Si hace falta, reduce también la altura de las ventanas para que el conjunto quepa por arriba y por abajo. Durante el gesto se sigue la ventana activa; la corrección de esa ventana se aplica cuando termina el movimiento o la animación. Las otras ventanas adoptan el mismo marco ajustado.

Pulsa **⌘1** a **⌘9** para seleccionar una pestaña del grupo activo de izquierda a derecha. Estos atajos tienen prioridad sobre los de la app solo si existe la pestaña correspondiente. También funcionan con el teclado numérico.

En **Ajustes → Espacios de trabajo**, crea espacios con un nombre y sus palabras clave usando **+**. Al poner al frente una pestaña de un espacio, los demás grupos muestran su primera pestaña coincidente. Funciona al seleccionar una pestaña con el ratón, con los atajos de Grupico o al activar su ventana desde la propia app, el Dock o el menú Ventana. No hay un modo que activar: sin espacios definidos, la app funciona como antes. Los espacios existentes se conservan y funcionan automáticamente.

Por ejemplo, crea **Inspiración** con `inspi` y `desins`, y **Desarrollos** con `desa`, `develop` y `crpdp`. Al activar una pestaña cuyo título visible contenga `inspi` o `desins`, cada uno de los demás grupos selecciona su primera pestaña de Inspiración, de izquierda a derecha, sin distinguir mayúsculas. Se incluyen los nombres manuales y los aplicados por reglas. Los grupos sin coincidencias conservan su selección; la pestaña elegida y el foco del teclado permanecen en el grupo de origen.

**⌘1…⌘9** siempre selecciona la pestaña correspondiente del grupo activo cuando el ajuste de atajos está habilitado. Si esa pestaña pertenece a un espacio, los otros grupos la acompañan. Si coincide con varios espacios, se usa el primero según el orden de ajustes; puedes cambiar su prioridad con las flechas de subir y bajar. No hay límite de nueve espacios ni atajos asignados a los espacios. Si la pestaña no coincide con ninguno, solo cambia el grupo actual. Los espacios y sus palabras clave se guardan al salir.

Las pestañas que pertenecen a un espacio muestran su nombre a continuación del título, separado por cuatro espacios y con la misma tipografía, al 50 % de opacidad. Ese nombre sigue la misma prioridad de coincidencias que la sincronización y se actualiza al cambiar el título o los ajustes del espacio.

**Juntar ventanas automáticamente** está activado por defecto y recuerda la elección al reiniciar. Al iniciar Grupico, activar el ajuste o conceder Accesibilidad, agrupa una vez las ventanas compatibles de todos los escritorios. Mantiene grupos independientes por escritorio, sin trasladar ventanas entre ellos. Al abrir una segunda ventana compatible de una app, reúne sus ventanas en el escritorio al que pertenecen; si ya hay un grupo allí, añade la nueva pestaña. Utiliza notificaciones de Accesibilidad y no hace búsquedas periódicas. Si macOS no proporciona la pertenencia a escritorios, procesa cada escritorio al visitarlo. Desactivar la opción mantiene los grupos existentes.

Al pulsar **Agrupar apps en grupos**, en el menú del icono de la barra de macOS, se crea un grupo por cada app con al menos dos ventanas compatibles en el espacio actual. Cada grupo toma el nombre de su app y conserva como seleccionada su ventana que estaba delante. Solo cuenta ventanas normales, no minimizadas y que permitan moverse y redimensionarse. Las ventanas de otros espacios y las apps excluidas quedan fuera. Si ya existe un grupo de esa app en ese escritorio, añade las ventanas sueltas a él; conserva las agrupaciones mixtas creadas manualmente. Repetir la acción no duplica pestañas. La agrupación por apps no activa sucesivamente sus ventanas.

El menú también permite mostrar grupos, pausar el gesto y separar todas las ventanas. Cerrar la pantalla de inicio mantiene la app funcionando. **Salir de Grupico siempre cierra la app**: intenta restaurar las ventanas y, si alguna no responde o no acepta la restauración, la deja en su estado actual, sin alertas ni cancelación de la salida.

Al salir se detienen primero la agrupación automática y la sincronización de ventanas. La restauración tiene un presupuesto breve de tiempo y llamadas AX limitadas; después se retiran todas las cabeceras, aunque queden ventanas sin restaurar. Las ventanas siguen abiertas en sus propias apps. **Separar todas** y **Recuperar ventanas pendientes** mantienen la posibilidad de reintentar mientras Grupico siga abierto.

## Cómo funciona y límites

macOS no ofrece una API pública para incrustar las ventanas de otro proceso en un `NSWindow`. Grupico coordina las ventanas reales con [Accessibility / AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement): superpone las ventanas debajo de una cabecera y lleva la seleccionada al frente. Al desactivar una pestaña, su ventana queda debajo de las demás sin minimizarse. La ventana de Grupico ocupa únicamente la cabecera, sin superficie detrás de las apps ni bordes laterales o inferiores. No usa capturas ni réplicas de las apps.

- Cada pestaña representa una ventana concreta, incluso si hay varias de la misma app.
- Cambiar de pestaña no minimiza ventanas. Solo se minimiza el grupo cuando el usuario minimiza explícitamente la cabecera o la ventana activa.
- Las apps conservan su barra de título, sus tamaños mínimos y sus diálogos propios. Algunas apps pueden rechazar las operaciones de Accesibilidad.
- La cabecera es un panel de 28 puntos de alto que se ajusta al ancho de las pestañas. Las pestañas se apoyan directamente en el borde superior de la ventana y conservan el tinte del grupo. Los clics fuera de la tira llegan a las ventanas o al escritorio que hay detrás. El panel no aparece en Mission Control ni en el ciclo de ventanas. Al activar una ventana del grupo, la cabecera se coloca detrás de las ventanas del grupo que están al frente y antes de la primera ventana ajena.
- Pulsar el fondo de la cabecera trae sus ventanas al frente y activa la seleccionada una vez terminado el clic o el arrastre, para no interrumpir el movimiento cambiando de app a mitad del gesto. Cambiar de pestaña eleva solamente la ventana seleccionada, sin elevar sucesivamente las demás. La selección se procesa después del evento del botón y no se repite desde el temporizador de geometría.
- Los bordes y las esquinas de las apps mantienen el redimensionado nativo. Los avisos de Accesibilidad inician el seguimiento de la ventana activa: la cabecera y las demás ventanas acompañan su movimiento y redimensionado. Durante ese gesto no se escribe en la posición ni el tamaño de la ventana que está manipulando el usuario. Cambiar la anchura de la cabecera ajusta las apps conservando su altura.
- Cada grupo utiliza un `CADisplayLink` asociado a su cabecera para seguir el refresco del monitor, hasta 120 Hz según la pantalla y las decisiones de macOS. El ciclo continúa durante el seguimiento de eventos de AppKit y cambia de pantalla junto con la cabecera. Se detiene al quedar quieto el grupo, una vez terminados los ajustes pendientes: en reposo no recibe callbacks de pantalla. Se reactiva con los gestos del ratón, los avisos AX o los movimientos de la cabecera. Los cambios de posición y tamaño se envían mediante una cola serial por ventana: las ventanas de una misma app pueden avanzar sin esperar las respuestas AX de sus hermanas. Cada ventana conserva solamente el último marco pendiente y mantiene el orden de sus propias operaciones de tamaño y posición.
- El ciclo de geometría no ordena ventanas ni activa apps. Durante un movimiento nativo se lee la geometría de esa ventana desde WindowServer; no se hacen dos consultas AX por fotograma. Mientras está pulsado el botón izquierdo y la app seleccionada está en primer plano, se comprueba su geometría sin esperar un aviso AX. La cabecera cambia de posición sin forzar su redibujado síncrono. Los cambios de foco de Accesibilidad y la activación de apps actualizan la pestaña seleccionada sin volver a activar la ventana ni elevar las demás. También se revisa la cabecera al terminar un clic en otra app, incluso si su pestaña ya estaba seleccionada; esta detección es independiente del gesto Control + arrastrar. La comprobación de estado cada 0,75 segundos sigue detectando ventanas cerradas y minimizadas, y sirve de respaldo para apps que no emiten avisos. Las pausas necesarias para trasladar/restaurar ventanas y minimizar el grupo se conservan.
- Cuando SkyLight está disponible, una suscripción compartida recibe avisos directos de movimiento y tamaño de las ventanas seleccionadas. Agrupa las ráfagas y las entrega por el run loop de AppKit en modos comunes; la cabecera y las ventanas hermanas se actualizan sin esperar al siguiente fotograma. Se consulta la geometría individual con `SLSGetWindowBounds`, validando el propietario, la visibilidad y los límites. Si faltan símbolos privados o falla una lectura, se usa la consulta pública. Si transcurre un intervalo real de pantalla sin avisos durante el gesto, el seguimiento por refresco vuelve a consultar la ventana; no espera un margen fijo de 33 ms. No se añaden temporizadores ni consultas periódicas en reposo; al pausar o cerrar grupos se retiran sus suscripciones.
- Las respuestas de sincronización llevan una revisión para descartar resultados antiguos después de mover, cambiar o trasladar ventanas. Los observadores se retiran al liberar ventanas o cerrar el grupo.
- Mover la cabecera solo cambia posiciones; los tamaños solo se envían cuando cambian. Al terminar el gesto se comprueban los tamaños aceptados por las apps y se respeta el mayor tamaño mínimo, sin deshacer el redimensionado durante el arrastre.
- Se pueden crear varios grupos. La incorporación admite ventanas sueltas; la fusión de grupos completos no está implementada.
- La agrupación automática funciona por separado en cada escritorio. Pantalla completa, Stage Manager y trasladar grupos entre Spaces no se coordinan en esta versión. Las ventanas asignadas a varios escritorios quedan fuera de la agrupación automática.
- Los grupos duran durante la sesión; no se restauran al reiniciar la app.
- Mover pestañas entre grupos conserva la posición original guardada al agrupar la ventana por primera vez: **Liberar ventana** sigue recuperando esa posición. Si la app rechaza el traslado, la pestaña permanece en su grupo de origen.
- Al forzar la salida o ante un fallo del proceso no se ejecuta la restauración. Las ventanas siguen perteneciendo a sus apps y pueden recuperarse desde sus menús Ventana o el Dock.
- La app no está aislada con App Sandbox porque necesita controlar ventanas de otros procesos. La observación y lectura de geometría pueden usar APIs privadas opcionales de SkyLight; mover y redimensionar las ventanas ajenas sigue haciéndose mediante Accesibilidad. El seguimiento público se conserva como respaldo.

## Referencia de implementación

La integración de avisos de Accesibilidad, el seguimiento de movimientos nativos y la reconciliación del foco se han revisado tomando como referencia [Tabbed](https://github.com/zimengxiong/tabbed/tree/9481b628767921bd1af1b90c4d7448282c9757b6). La atribución y su licencia MIT se incluyen en [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) y en los recursos de la app. Grupico mantiene las pestañas inactivas debajo de las demás ventanas.

La vía opcional de avisos y geometría de WindowServer se ha contrastado con el uso de SkyLight de [JankyBorders](https://github.com/FelixKratz/JankyBorders). La suscripción compartida, la entrega de avisos y la integración con la cabecera se implementan en `WindowServerMonitor`.

La agrupación entre escritorios consulta su pertenencia mediante SkyLight y el identificador de cada ventana AX, con acceso solo de lectura. Esto evita confundir ventanas de distintos escritorios con las mismas coordenadas. Las exclusiones se comprueban por identificador y ruta de la app (incluidas apps auxiliares internas), y admiten tanto el identificador de Simulator como el de Device Hub.

Excluir una app evita futuras agrupaciones por reglas y desde **Agrupar apps en grupos**; no separa los grupos que ya estaban creados. La agrupación manual con Control sigue disponible.

## Validación

`./script/test_settings.sh` abre una app de pruebas con preferencias propias para comprobar la ventana de ajustes AppKit: edición y persistencia de reglas, colores, grupos, apps excluidas, nombres y palabras clave de espacios, orden, selección y reapertura. Genera capturas en `build/tests/settings-*.png`. No modifica los ajustes de Grupico.

`./script/test.sh` comprueba conversión de coordenadas en varios monitores (incluidos monitores encima y a la izquierda), separación entre la cabecera y las apps, movimiento y anchura de la cabecera, límites de pantalla y distinción entre arrastrar/redimensionar.

También comprueba dónde colocar la cabecera cuando una ventana ajena se interpone, cuando varias ventanas del grupo están al frente y cuando otra app tiene el primer plano. Comprueba el orden de superposición al cambiar de pestaña, reseleccionarla, añadir ventanas y separarlas: la seleccionada queda al frente y la anterior al fondo del grupo, conservando todas las ventanas.

Las pruebas de sincronización comprueban que mover no produce escrituras de tamaño, que los marcos sin cambios no producen escrituras y que, al recibir 500 posiciones mientras una ventana está bloqueada, esta solo recibe la última pendiente y las demás pueden avanzar sin esperarla, aunque pertenezcan a la misma app. También comprueban la serialización de operaciones de una misma ventana, el tamaño mínimo combinado al terminar y la pausa de las colas antes de restaurar ventanas.

Las comprobaciones de la tira de pestañas cubren anchuras variables, huecos sin solapamiento, cambios de posición al cruzar las pestañas vecinas y estabilidad del hueco con el ratón quieto.

`./script/test_tab_name_editing.sh` comprueba el doble clic sobre una pestaña real, la entrega de clics al campo, la conservación del borrador al actualizar el título o los controles de la pestaña, el guardado del nombre y la recuperación del título actual al guardar un nombre vacío. Utiliza ventanas de prueba propias, sin controlar otras apps.

Las comprobaciones de espacios de trabajo cubren la persistencia de nombres, orden y palabras clave, las búsquedas sin distinguir mayúsculas, las palabras vacías, la primera coincidencia según el orden de pestañas y los títulos personalizados o aplicados por reglas.

`./script/test_window_panel.sh` abre y cierra ventanas temporales para comprobar que la cabecera no invade el espacio de las apps, la entrega de clics, la incapacidad del panel para tomar el foco fuera de la edición del nombre y el cambio de anchura con altura fija. Las comprobaciones del editor cubren la selección inicial, Intro, Escape, Tabulador, nombres vacíos, clic fuera, pérdida de foco y retirada del campo; `--inline-rename-only` las ejecuta de forma aislada. Comprueba también que el ciclo de pantalla entrega fotogramas durante el seguimiento de eventos, deja de entregar callbacks en reposo y puede reactivarse. `--display-loop-only` ejecuta únicamente estas comprobaciones del ciclo de pantalla.

`./script/build_and_run.sh --verify` compila, abre el bundle y comprueba que el proceso sigue activo. `--build` solo compila; `--debug` abre LLDB; `--logs` y `--telemetry` muestran el registro del proceso.

`./script/test_window_panel.sh --space-visibility-only` comprueba que una cabecera se oculta al desaparecer su ventana de referencia, no reaparece al activar Grupico y se recupera al volver a mostrar la ventana. Simula la ausencia en otro escritorio ocultando una ventana propia; no cambia el escritorio del usuario.

La interacción entre procesos requiere la prueba manual con Accesibilidad activada:

- Con tres escritorios y grupos en el primero y el segundo, abrir y cerrar Ajustes en el primero. Reabrirlos desde el segundo y el tercero, también dejándolos abiertos entre cambios: deben aparecer en el escritorio actual sin cambiar de escritorio ni arrastrar cabeceras de otros grupos. Volver a cada grupo y comprobar que conserva su cabecera y que permite cambiar de pestaña.

Las comprobaciones automatizadas no miden la fluidez visual de todas las apps. Estos casos requieren una comprobación manual con las apps concretas y Accesibilidad activada:

- Agrupar dos apps directamente al soltar con Control y comprobar que soltar sin Control no las agrupa.
- Con tres escritorios, abrir dos ventanas de la misma app en cada uno y activar **Juntar ventanas automáticamente**: deben crearse tres grupos independientes, sin cambiar de escritorio ni trasladar ventanas. Repetir con una regla que reúna varias apps y con ventanas de igual tamaño y posición en distintos escritorios.
- Excluir Simulator/Device Hub y abrir dos simuladores: deben permanecer sin agrupar tanto al arrancar como al crear más ventanas y al pulsar **Agrupar apps en grupos**. Comprobar también una exclusión guardada con el identificador antiguo de Simulator.
- Con **Juntar ventanas automáticamente** activado, iniciar Grupico con dos ventanas de Finder abiertas. Comprobar que se agrupan sin usar el menú. Repetir concediendo Accesibilidad después del arranque. Abrir otras dos ventanas a la vez. Comprobar que hay un único grupo con cuatro pestañas. Desactivar el ajuste, reiniciar y comprobar que la siguiente ventana queda suelta.
- Con la agrupación automática desactivada, arrancar con varias ventanas normales de Finder y otra app: no debe agruparlas hasta pulsar **Agrupar apps en grupos** en el menú del icono de la barra. Entonces debe aparecer un grupo por app con varias ventanas del espacio actual. Las apps con una sola ventana y las ventanas de otros espacios o minimizadas deben quedar sin agrupar. Repetir el arranque sin permiso y concederlo: tampoco debe agrupar hasta pulsar la opción del menú.
- Repetir **Agrupar apps en grupos** desde el icono de la barra: no debe duplicar pestañas. Abrir otra ventana de una app ya agrupada y repetir: debe añadirse a su grupo. Probar también con dos ventanas superpuestas de igual tamaño y posición.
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
- Hacer doble clic en una pestaña seleccionada y en otra inactiva: el título se convierte en un campo con el texto seleccionado. Probar Intro, Tabulador, Escape y clic fuera, nombres largos, acentos, emojis y un nombre vacío. Cambiar el título de la app durante la edición: el borrador debe conservarse. Repetir con iconos y botones ocultos, pestañas estrechas, desplazamiento horizontal y **Renombrar…** desde el menú contextual. Al terminar, el teclado debe volver a la app.
- Comprobar que los títulos y los botones de las pestañas quedan nítidos delante del cristal y que funcionan el cierre, el menú contextual y el arrastre del fondo de la cabecera.
- Separar una pestaña y cerrar la cabecera, comprobando la posición original.
- Cerrar una ventana o terminar una app agrupada; el resto del grupo debe seguir disponible.
- Minimizar/restaurar la cabecera y salir normalmente de Grupico.
- Repetir con otro monitor, una ventana con tamaño mínimo grande y un diálogo abierto.

El código se divide en modelos, estado compartido, servicios de Accesibilidad/gesto y vistas. Los ajustes utilizan una ventana y controles de AppKit, con navegación mediante una barra de herramientas nativa; la pantalla de acceso y el menú de la barra siguen en SwiftUI. `VentanicaWindowController` concentra las operaciones de AppKit sobre la cabecera.
