# Essentials

Instala os programas essenciais depois de formatar o Windows, com um clique.

Interface inspirada em [joaolatczuk.com.br](https://joaolatczuk.com.br/). Usa o **winget**, que já vem no Windows 10/11, então cada programa é baixado da fonte oficial.

## Como usar

1. Dê dois cliques em **`INICIAR.bat`**. Ele pede permissão de administrador uma única vez.
2. Na tela **Programas**, marque o que quer instalar e clique em **Instalar**. O que já está no PC aparece como *instalado* e é pulado.

| Tela | O que faz |
|---|---|
| **01 · Programas** | Instala os programas do `apps.json` (winget, Microsoft Store ou instalador local). Tem busca (**Ctrl+F**) e perfis prontos |
| **02 · Ajustes** | Liga e desliga ajustes do Windows, escolhe o que abre com o PC e remove apps que vêm com o Windows |
| **03 · Drivers** | Mostra as placas de vídeo e instala drivers do Windows Update. O NVIDIA App cuida do driver Game Ready |
| **04 · Backup** | Salva a lista de programas deste PC antes de formatar e restaura depois |
| **05 · Atualizações** | Atualiza todos os programas instalados (`winget upgrade --all`) |

- Quando alguma instalação pede reinício, o app **pergunta antes de reiniciar**.
- No canto inferior esquerdo dá para trocar entre o tema **Escuro** e o **Claro**, com as cores do kit de marca. Na primeira vez, o app segue o modo do Windows.
- Todo o processo fica registrado em `logs/`.

## Antes de formatar

1. Abra a tela **Backup** e clique em **Fazer backup agora**.
2. Copie a pasta `Essentials` inteira para um pen drive ou para a nuvem.

## Perfis

Na tela **Programas**, os botões **Básico**, **Gamer**, **Dev** e **Escritório** marcam um conjunto pronto de programas (os que já estão instalados são pulados). Eles ficam na seção `perfis` do `apps.json`:

```json
{ "nome": "Gamer", "descricao": "Lojas de jogos, drivers, voz e gravação", "apps": [ "Valve.Steam", "Discord.Discord" ] }
```

Em **Meus perfis** dá para salvar a seleção atual num arquivo `.json`, importar o perfil de outra pessoa e abrir a pasta `perfis/`, onde eles ficam guardados.

## Ajustes

A tela **Ajustes** mostra o estado atual de cada ajuste deste PC: o que está marcado já vale. Marque ou desmarque e clique em **Aplicar**. Os ajustes do Windows e os programas que abrem com o PC podem ser desfeitos do mesmo jeito. Já os apps removidos só voltam reinstalando pela Microsoft Store, e o app pede confirmação antes de remover. Alguns ajustes reiniciam o Explorador para valer na hora, e a barra de tarefas pisca.

## Adicionar programas

Edite o `apps.json`. Para achar o ID de um programa, use `winget search nome-do-programa`.

```json
{ "nome": "Programa X", "id": "Empresa.ProgramaX", "recomendado": true }
```

Para um app da Microsoft Store, adicione `"source": "msstore"`. Para um instalador próprio, coloque o arquivo em `instaladores/`:

```json
{ "nome": "Programa Y", "instalador": "instaladores\\programa.exe", "args": "/S", "detectar": "Programa Y", "recomendado": true }
```

Instaladores locais só são executados se tiverem **assinatura digital válida**. Os arquivos `.exe`/`.msi` não vão para o Git (são grandes e de terceiros), então baixe-os de novo do site oficial ao clonar.

## Estrutura

```
INICIAR.bat        atalho de execução (pede admin)
Essentials.ps1     interface (WPF)
lib/ui.xaml        layout das telas
lib/core.ps1       instalação, drivers, backup
apps.json          lista de programas
assets/            marca: logo e ícone (kit de marca), essentials.ico e fonte Inter
instaladores/      instaladores locais (não versionados)
```

## Gerar o .exe e o instalador

```
powershell -ExecutionPolicy Bypass -File build\build.ps1 -Version 1.0.0
```

Gera em `dist/`:

- **`Essentials.exe`**: abre o app sem a janela do console e pede administrador uma vez. Precisa ficar na mesma pasta do `Essentials.ps1` (pode substituir o `INICIAR.bat`).
- **`Essentials-Setup-1.0.0.exe`**: instala em `Arquivos de Programas\Essentials`, cria atalhos no Menu Iniciar (e na Área de Trabalho, se marcado) e aparece em *Aplicativos instalados* para desinstalar. Na versão instalada, backups, logs e o tema escolhido ficam em **`Documentos\Essentials`**.

O ícone `assets/essentials.ico` é montado a partir dos PNGs de `assets/icone/` (kit de marca) por `build/make-icon.ps1`. Ao atualizar o kit, copie os novos PNGs para lá e rode o build de novo.

**Assinatura (opcional):** sem assinatura, o pedido de permissão do Windows mostra "Editor desconhecido". Se houver no seu usuário um certificado de assinatura de código com "JoaoLatczuk" no nome (ou passando `-Certificado <thumbprint>`), o build assina o `Essentials.exe` e o instalador, e passa a aparecer "Editor verificado: JoaoLatczuk". Para isso valer em qualquer PC, o certificado precisa ser emitido por uma autoridade certificadora. O `build/make-cert.ps1` cria um autoassinado, que só vale no PC onde for marcado como confiável.

Use `-ComInstaladores` para embutir a pasta `instaladores/` no setup (ele fica bem maior). Requer o [Inno Setup 6](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`); o launcher é compilado com o `csc` do .NET Framework, que já vem no Windows.
