# Antenna

TV digitale terrestre e radio per **Pinnacle PCTV Hybrid Pro 330e** (USB `2304:0226`) su Windows x64 e macOS (Apple Silicon e Intel). Il ricevitore legge il segnale dall’antenna. L’app cerca i canali, salva la numerazione italiana e mostra la diretta con libVLC.

**[Scarica per Mac](https://github.com/fedeinfe/Antenna/releases/latest/download/Antenna-macOS-universal.zip)** · **[Scarica per Windows](https://github.com/fedeinfe/Antenna/releases/latest/download/Antenna-Windows-x64.zip)** · [Release e checksum](https://github.com/fedeinfe/Antenna/releases/latest) · [Licenza GPL-2.0](LICENSE)

## macOS 14 o successivo

1. Estrai **Antenna-macOS-universal.zip** e trascina **Antenna.app** in Applicazioni. Lo stesso file contiene le versioni Apple Silicon e Intel.
2. Apri **Antenna**. L’app ha una firma locale e non è autenticata da Apple. Se macOS blocca l’avvio e ti fidi della provenienza del file, segui la [guida Apple](https://support.apple.com/it-it/102445) per scegliere **Apri comunque** in **Impostazioni di Sistema → Privacy e sicurezza**.
3. Collega l’antenna alla **PCTV 330e** e la chiavetta al Mac. Se macOS chiede l’autorizzazione per l’accessorio USB, consenti il collegamento. Non servono estensioni di sistema.
4. Premi **Sintonizza canali** e scegli **Scarica e continua**. Al primo utilizzo serve Internet per i tre firmware da LibreELEC su GitHub e per VLC 3.0.24 da VideoLAN (fino a 65 MB). L’app verifica i download con SHA-256 e salva i componenti in `~/Library/Application Support/Antenna`. Il primo avvio del lettore può richiedere qualche minuto. In seguito puoi guardare la TV offline.
5. Seleziona un canale. Usa ⌘F per cercare, ⌘D per i preferiti, ⌘M per l’audio e ⌘Invio per lo schermo intero. I canali sono salvati in `~/Library/Application Support/Antenna/Canali.tsv`.

## Windows 10 e 11 x64

1. Scarica **Antenna-Windows-x64.zip** dalle release ed estrai tutta la cartella. Il programma è portatile e non ha una firma Authenticode. Servono .NET Framework 4.8 e [VLC 3 per Windows a 64 bit](https://www.videolan.org/vlc/download-windows.html) installato con il programma di installazione di VideoLAN.
2. Collega l’antenna alla **PCTV 330e** e la chiavetta a una porta USB 2.0 o superiore. Per questa app l’interfaccia USB 0 deve usare **WinUSB**.
3. Apri **Antenna.exe** e premi **Sintonizza canali**. Al primo avvio conferma il download dei firmware. L’app ne controlla l’integrità con SHA-256 prima dell’uso.
4. Scegli un canale oppure digita il nome o il numero e premi Invio. Con **Pag su** e **Pag giù** cambi canale, con **Ctrl+M** disattivi l’audio e con **F11** entri a schermo intero. Premi **Esc** per tornare alla finestra.

### Se Windows non vede il ricevitore

In Gestione dispositivi controlla l’ID hardware `USB\VID_2304&PID_0226` e il driver in uso. Se è già WinUSB, chiudi eventuali altre app TV. Se il driver è diverso, prima annota quello originale per poterlo ripristinare. Sostituirlo può impedire il funzionamento del software Pinnacle.

Per associare WinUSB puoi usare [Zadig](https://zadig.akeo.ie/). In **Options → List All Devices** scegli esclusivamente la **PCTV 330e** con ID **2304 0226**, interfaccia 0 se indicata. Verifica l’identificativo prima di scegliere **WinUSB** e installare il driver. Se l’ID non coincide, fermati. Antenna non cambia i driver di sistema. Per tornare al software precedente, ripristina o reinstalla il driver originale in Gestione dispositivi. [Documentazione libusb per Windows](https://github.com/libusb/libusb/wiki/Windows).

### Dati locali e avvio offline

Windows salva canali e preferiti in `%LOCALAPPDATA%\Antenna`. Per preparare un computer offline, copia i tre file elencati in [fw/SHA256SUMS](fw/SHA256SUMS) nella sottocartella `firmware`. Il pulsante **Firmware** verifica i file. Il lettore usa l’installazione locale di VLC. Una volta completata la configurazione, la diretta funziona senza Internet.

## Ricezione e compatibilità

- Il profilo italiano copre 28 frequenze UHF (canali 21–48) e 8 VHF (5–12). La scansione richiede circa due minuti. Se la annulli o se non trova servizi, l’app conserva l’elenco precedente.
- Le frequenze alternative con lo stesso nome, numero e identificativo di servizio vengono raggruppate. Un’emittente può comparire su più numeri. Il cambio canale richiede alcuni secondi.
- La 330e riceve DVB-T. Le trasmissioni esclusivamente DVB-T2, i servizi cifrati, i contenuti interattivi HbbTV e altri modelli di chiavetta non sono supportati.
- La ricezione è stata provata su Apple Silicon con la PCTV 330e. Il pacchetto universale è stato verificato su Apple Silicon con un flusso MPEG-TS sintetico. La versione Intel non è stata eseguita su un Mac Intel. La versione Windows è sperimentale. I test su Windows usano un flusso MPEG-TS sintetico e non verificano il collegamento fisico USB.

## Compilazione e test Mac

Con i Command Line Tools di Apple esegui `./bootstrap.sh`. Trovi l’app in `build/universal/Antenna.app` e l’archivio in `build/release/Antenna-macOS-universal.zip`. Lo script scarica libusb e gli header di VLC, verifica i checksum e firma localmente l’app.

Per verificare audio e video senza chiavetta, dopo la compilazione esegui questi comandi con FFmpeg disponibile. Il test inizializza una cartella separata scaricando firmware e lettore e riproduce un segnale sintetico.

```sh
ffmpeg -v error -y -f lavfi -i testsrc2=s=320x240:r=25 -f lavfi -i sine=frequency=600 -t 7 -c:v mpeg2video -c:a mp2 -f mpegts build/prova.ts
clang -Wall -O2 -fobjc-arc -framework Cocoa -Ibuild/VLC.app/Contents/MacOS/include tests/mac.m -o build/mac-test
build/mac-test "$PWD/build/test-cache" build/prova.ts
ANTENNA_FW="$PWD/build/test-cache/firmware" build/universal/tuner --check-firmware
```

## Compilazione e test Windows

Servono Visual Studio Build Tools con gli strumenti desktop .NET Framework, GCC MinGW-w64 x64, 7-Zip e curl nel PATH. Esegui il comando da PowerShell nella cartella del progetto.

```powershell
./windows/build.ps1 -Test
```

Trovi l’archivio in `build/Antenna-Windows-x64.zip`. Senza `-Test` viene eseguita solo la compilazione. Il test usa un flusso locale generato con FFmpeg, controlla le tabelle DVB e la lista canali, avvia WinForms e verifica la decodifica di audio e video con libVLC. [Esecuzioni su GitHub Actions](https://github.com/fedeinfe/Antenna/actions/workflows/windows.yml).

## Sorgenti e licenze

- [driver](driver) contiene il backend USB comune in C, l’adattamento del driver Linux DRXD e il parser PAT/PMT/SDT/NIT.
- [app](app) contiene l’interfaccia AppKit per macOS. [windows](windows) contiene l’interfaccia WinForms e il caricatore firmware per Windows.
- Codice rilasciato sotto [GNU GPL versione 2](LICENSE). Vedi [NOTICE.txt](NOTICE.txt) per dipendenze e attribuzioni. I firmware binari di terzi sono esclusi dal repository e da entrambi gli archivi pubblicati.
