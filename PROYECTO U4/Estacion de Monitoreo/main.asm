; ==============================================================
; Proyecto Unidad 4: Estacion de monitoreo (simulado con USB)
; Lenguajes de Interfaz - TecNM Campus Culiacan
; Leonardo David Garcia Leyva
; Jesus Armando Gastelum Medina
; Jose Esteban Villalva Felix
; ==============================================================
INCLUDE Irvine32.inc

GetLogicalDrives         PROTO
GetFileAttributesA       PROTO, lpFile:PTR BYTE
GetPrivateProfileStringA PROTO, lpApp:PTR BYTE, lpKey:PTR BYTE, lpDef:PTR BYTE, lpRet:PTR BYTE, nSize:DWORD, lpFile:PTR BYTE
GetPrivateProfileIntA    PROTO, lpApp:PTR BYTE, lpKey:PTR BYTE, nDef:SDWORD, lpFile:PTR BYTE

; ---------- constantes ----------
FILA        EQU 5                 ; renglon fijo de estado
COL         EQU 2
CL_ESPERA   EQU 7                 ; gris claro sobre negro
CL_DETECT   EQU 3                 ; cian sobre negro
CL_LEE      EQU 15 + 1*16         ; blanco sobre azul
CL_VERDE    EQU 10                ; verde claro sobre negro
CL_ERROR    EQU 12                ; rojo claro sobre negro
F_LEER      EQU 80000000h
F_ESCRIBIR  EQU 40000000h
F_COMPARTIR EQU 1
F_ABRIR     EQU 3                 ; OPEN_EXISTING
F_CREAR     EQU 2                 ; CREATE_ALWAYS (reemplaza resultados.csv)
F_NORMAL    EQU 80h
INVALIDO    EQU -1
BUFSZ       EQU 16384

; ---------- macros ----------
Msg MACRO color, texto            ; muestra un mensaje fijo con su color
    mov  eax, color
    mov  edx, OFFSET texto
    call Mostrar
ENDM

Ir MACRO                          ; Gotoxy al renglon de estado
    mov  dh, FILA
    mov  dl, COL
    call Gotoxy
ENDM

AbrirArch MACRO ruta, acceso, modo
    INVOKE CreateFileA, OFFSET ruta, acceso, F_COMPARTIR, 0, modo, F_NORMAL, 0
    mov  hArch, eax
ENDM

.data
sEspera   BYTE "Esperando memoria USB...",0
sDetect   BYTE "USB detectada: ",0
sLeyendo  BYTE "Leyendo archivo...",0
sLectura  BYTE "Lectura ",0
sDosP     BYTE ": ",0
sUnidad   BYTE " C",0
sFin      BYTE "Proceso terminado. Puede retirar la USB.",0
sErrAbrir BYTE "Error al abrir lecturas.csv",0
sErrEscr  BYTE "Error al escribir resultados.csv",0
sCab      BYTE "sitio,numero,temperatura_c",13,10,0
blancos   BYTE 70 DUP(' '),0
kSensor   BYTE "sensor",0
kSitio    BYTE "SITIO",0
kInt      BYTE "INTERVALO_MS",0
vacio     BYTE 0
iniPath   BYTE "X:\sensor.ini",0       ; la letra X se sustituye en tiempo de ejecucion
csvPath   BYTE "X:\lecturas.csv",0
resPath   BYTE "X:\resultados.csv",0
sitio     BYTE 64 DUP(0)
temp      BYTE 32 DUP(0)
unidades  DWORD 0                      ; mascara de unidades ya vistas
actuales  DWORD 0
nuevas    DWORD 0
activa    BYTE 0                       ; letra de la USB en uso (0 = ninguna)
intervalo DWORD 0
hArch     DWORD 0
nBytes    DWORD 0
totalOut  DWORD 0
curPtr    DWORD 0
endPtr    DWORD 0
outPtr    DWORD 0
numLect   DWORD 0

.data?
bufIn     BYTE BUFSZ+1 DUP(?)
bufOut    BYTE 65536 DUP(?)

.code
; ---------- Preparar: limpia el campo completo y deja el cursor al inicio (EAX = color)
Preparar PROC
    push eax
    mov  eax, 7
    call SetTextColor
    Ir
    mov  edx, OFFSET blancos
    call WriteString
    pop  eax
    call SetTextColor
    Ir
    ret
Preparar ENDP

; ---------- Mostrar: EAX = color, EDX = texto
Mostrar PROC
    push edx
    call Preparar
    pop  edx
    call WriteString
    ret
Mostrar ENDP

; ---------- AppendStr: copia la cadena ESI al destino EDI (EDI avanza)
AppendStr PROC
cpLoop:
    lodsb
    test al, al
    jz   cpFin
    stosb
    jmp  cpLoop
cpFin:
    ret
AppendStr ENDP

; ---------- AppendNum: escribe EAX en decimal en EDI (EDI avanza)
AppendNum PROC USES ebx ecx edx
    mov  ebx, 10
    xor  ecx, ecx
dvLoop:
    xor  edx, edx
    div  ebx
    push edx
    inc  ecx
    test eax, eax
    jnz  dvLoop
pnLoop:
    pop  eax
    add  al, '0'
    stosb
    loop pnLoop
    ret
AppendNum ENDP

; ---------- Sesion: procesa la unidad 'activa'. Devuelve EAX=1 si tenia perfil, 0 si no
Sesion PROC USES ebx esi edi
    mov  al, activa                    ; letra de la unidad en las tres rutas
    mov  iniPath, al
    mov  csvPath, al
    mov  resPath, al
    INVOKE GetFileAttributesA, OFFSET iniPath
    cmp  eax, INVALIDO
    je   sinPerfil
    INVOKE GetPrivateProfileStringA, OFFSET kSensor, OFFSET kSitio, OFFSET vacio, OFFSET sitio, 63, OFFSET iniPath
    test eax, eax
    jz   sinPerfil
    INVOKE GetPrivateProfileIntA, OFFSET kSensor, OFFSET kInt, 2000, OFFSET iniPath
    mov  intervalo, eax

    Msg  CL_DETECT, sDetect
    mov  edx, OFFSET sitio
    call WriteString
    mov  eax, 1200
    call Delay
    Msg  CL_LEE, sLeyendo
    mov  eax, 1500
    call Delay

    AbrirArch csvPath, F_LEER, F_ABRIR
    cmp  eax, INVALIDO
    je   errAbrir
    INVOKE ReadFile, hArch, OFFSET bufIn, BUFSZ, OFFSET nBytes, 0
    mov  ebx, eax
    INVOKE CloseHandle, hArch
    test ebx, ebx
    jz   errAbrir
    mov  ebx, nBytes                   ; solo se procesan los bytes entregados
    mov  BYTE PTR bufIn[ebx], 0
    mov  eax, OFFSET bufIn
    add  eax, ebx
    mov  endPtr, eax
    mov  numLect, 0

    mov  edi, OFFSET bufOut            ; encabezado de resultados.csv
    mov  esi, OFFSET sCab
    call AppendStr
    mov  outPtr, edi

    mov  esi, OFFSET bufIn             ; salta el encabezado de lecturas.csv
saltaEnc:
    cmp  esi, endPtr
    jae  encListo
    lodsb
    cmp  al, 10
    jne  saltaEnc
encListo:
    mov  curPtr, esi

siguiente:                             ; una fila del CSV por vuelta
    mov  esi, curPtr
    mov  edi, OFFSET temp
leeCampo:
    cmp  esi, endPtr
    jae  finLinea
    lodsb
    cmp  al, 10
    je   finLinea
    cmp  al, ' '
    jbe  leeCampo                      ; ignora CR, espacios y tabuladores
    cmp  edi, OFFSET temp + 30
    jae  leeCampo
    stosb
    jmp  leeCampo
finLinea:
    mov  BYTE PTR [edi], 0
    mov  curPtr, esi
    cmp  edi, OFFSET temp
    ja   hayDato
    cmp  esi, endPtr
    jb   siguiente                     ; linea vacia
    jmp  finCsv
hayDato:
    cmp  outPtr, OFFSET bufOut + 60000
    jae  finCsv
    inc  numLect
    mov  eax, CL_VERDE                 ; "Lectura n: t C" en el mismo renglon
    call Preparar
    mov  edx, OFFSET sLectura
    call WriteString
    mov  eax, numLect
    call WriteDec
    mov  edx, OFFSET sDosP
    call WriteString
    mov  edx, OFFSET temp
    call WriteString
    mov  edx, OFFSET sUnidad
    call WriteString
    mov  edi, outPtr                   ; misma medicion hacia resultados.csv
    mov  esi, OFFSET sitio
    call AppendStr
    mov  al, ','
    stosb
    mov  eax, numLect
    call AppendNum
    mov  al, ','
    stosb
    mov  esi, OFFSET temp
    call AppendStr
    mov  al, 13
    stosb
    mov  al, 10
    stosb
    mov  outPtr, edi
    mov  eax, intervalo
    call Delay
    jmp  siguiente

finCsv:                                ; guardar resultados.csv
    AbrirArch resPath, F_ESCRIBIR, F_CREAR
    cmp  eax, INVALIDO
    je   errEscr
    mov  eax, outPtr
    sub  eax, OFFSET bufOut
    mov  totalOut, eax
    INVOKE WriteFile, hArch, OFFSET bufOut, totalOut, OFFSET nBytes, 0
    mov  ebx, eax
    INVOKE CloseHandle, hArch          ; el archivo siempre se cierra
    test ebx, ebx
    jz   errEscr
    mov  eax, nBytes
    cmp  eax, totalOut                 ; se guardaron los bytes previstos?
    jne  errEscr
    Msg  CL_VERDE, sFin
    jmp  conPerfil
errEscr:
    Msg  CL_ERROR, sErrEscr
    jmp  conPerfil
errAbrir:
    Msg  CL_ERROR, sErrAbrir
conPerfil:
    mov  eax, 1
    ret
sinPerfil:
    xor  eax, eax
    ret
Sesion ENDP

; ---------- programa principal
main PROC
    call Clrscr
    Msg  CL_ESPERA, sEspera

ciclo:
    INVOKE GetLogicalDrives            ; bit 0 = A:, bit 1 = B:, ...
    mov  actuales, eax
    cmp  activa, 0
    jne  retenida

    mov  eax, actuales                 ; unidades que acaban de aparecer
    mov  edx, unidades
    not  edx
    and  eax, edx
    mov  nuevas, eax
    mov  eax, actuales
    mov  unidades, eax
    xor  ecx, ecx
sigBit:
    bt   nuevas, ecx
    jnc  noEsta
    mov  al, cl
    add  al, 'A'
    mov  activa, al
    push ecx
    call Sesion
    pop  ecx
    test eax, eax
    jnz  pausa                         ; hubo perfil: la sesion ya corrio una vez
    mov  activa, 0                     ; sin perfil: sigue esperando
noEsta:
    inc  ecx
    cmp  ecx, 26
    jb   sigBit
    jmp  pausa

retenida:                              ; estado final/error mientras siga conectada
    movzx ecx, activa
    sub  ecx, 'A'
    bt   actuales, ecx
    jc   pausa
    mov  activa, 0                     ; fue retirada: vuelve a esperar
    mov  eax, actuales
    mov  unidades, eax
    Msg  CL_ESPERA, sEspera
pausa:
    mov  eax, 250
    call Delay
    jmp  ciclo
    exit
main ENDP
END main