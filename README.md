# Antenna

TV digitale terrestre e radio per **Pinnacle PCTV Hybrid Pro 330e** (USB `2304:0226`) su Windows x64 e macOS Apple Silicon. Il ricevitore legge il segnale dall’antenna. L’app cerca i canali, salva la numerazione italiana e mostra la diretta con libVLC.

**[Scarica la versione Windows](https://github.com/fedeinfe/Antenna/releases/latest)** · [Compila per Mac](#macos-apple-silicon) · [Licenza GPL-2.0](LICENSE)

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

## macOS Apple Silicon

Installa i Command Line Tools di Apple, scarica i sorgenti e dalla cartella del progetto esegui questi comandi.

```sh
./bootstrap.sh
open build/Antenna.app
```

Lo script scarica le dipendenze, controlla i checksum e crea una copia con firma locale. Puoi trascinare l’app nella cartella Applicazioni. Non richiede estensioni di sistema. Se macOS chiede l’autorizzazione per l’accessorio USB, consenti il collegamento della PCTV.

Premi **Sintonizza canali** e scegli un nome dall’elenco. Usa ⌘F per cercare, ⌘D per i preferiti, ⌘M per l’audio e ⌘Invio per lo schermo intero. I canali sono salvati in `~/Library/Application Support/Antenna/Canali.tsv`.

## Ricezione e compatibilità

- Il profilo italiano copre 28 frequenze UHF (canali 21–48) e 8 VHF (5–12). La scansione richiede circa due minuti. Se la annulli o se non trova servizi, l’app conserva l’elenco precedente.
- Le frequenze alternative con lo stesso nome, numero e identificativo di servizio vengono raggruppate. Un’emittente può comparire su più numeri. Il cambio canale richiede alcuni secondi.
- La 330e riceve DVB-T. Le trasmissioni esclusivamente DVB-T2, i servizi cifrati, i contenuti interattivi HbbTV e altri modelli di chiavetta non sono supportati.
- Su Mac la ricezione è stata provata con l’hardware reale. La versione Windows è sperimentale. I test su Windows usano un flusso MPEG-TS sintetico e non verificano il collegamento fisico USB.

## Compilazione e test Windows

Servono Visual Studio Build Tools con gli strumenti desktop .NET Framework, GCC MinGW-w64 x64, 7-Zip, curl e tar nel PATH. Esegui il comando da PowerShell nella cartella del progetto.

```powershell
./windows/build.ps1 -Test
```

Trovi l’archivio in `build/Antenna-Windows-x64.zip`. Senza `-Test` viene eseguita solo la compilazione. Il test usa un flusso locale generato con FFmpeg, controlla le tabelle DVB e la lista canali, avvia WinForms e verifica la decodifica di audio e video con libVLC. [Esecuzioni su GitHub Actions](https://github.com/fedeinfe/Antenna/actions/workflows/windows.yml).

## Sorgenti e licenze

- [driver](driver) contiene il backend USB comune in C, l’adattamento del driver Linux DRXD e il parser PAT/PMT/SDT/NIT.
- [app](app) contiene l’interfaccia AppKit per macOS. [windows](windows) contiene l’interfaccia WinForms e il caricatore firmware per Windows.
- Codice rilasciato sotto [GNU GPL versione 2](LICENSE). Vedi [NOTICE.txt](NOTICE.txt) per dipendenze e attribuzioni. I firmware binari di terzi sono esclusi dal repository e dall’archivio Windows. La compilazione macOS li incorpora nella copia locale.
