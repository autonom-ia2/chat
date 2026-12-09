# Gravação da ligação que não chegou ao armazenamento (#3565)

## Contexto

Em 09/12/2026, as duas primeiras ligações gravadas da caixa WAHA 23 (conta 24) ficaram com o anexo registrado e o S3 respondendo `NoSuchKey`. A gravação estava `pronta`, o motor já tinha recebido a confirmação para apagar a cópia dele, e o resumo ficou em "sendo feito" para sempre.

A causa: `Waha::Ligacoes::Gravacao#anexar` criava o anexo com `io:`, e o ActiveStorage só envia o arquivo num `after_commit`. Com `load_defaults 7.0` os `after_commit` rodam na ordem inversa, e o `broadcast_message_update_for_audio` do Enterprise roda antes do envio. Ele quebrou no `Call#to_number` (consertado no #3555), a cadeia de callbacks parou, e o envio nunca aconteceu. Na repetição, o anexo existente bastava para marcar `pronta` e confirmar ao motor. O `ResumoJob` caiu no mesmo erro, no `send_update_event` logo depois de marcar `fazendo`, e nada tirava o resumo daí.

## Decisões

- **O arquivo sobe antes de o anexo existir** (`ActiveStorage::Blob.create_and_upload!`, depois o anexo com o blob). O envio não depende mais de nenhum callback do anexo.
- **"Guardado" é o arquivo no armazenamento, não o registro.** Antes de confirmar ao motor (no lembrete) e antes de pular o envio (na repetição), o job confere `service.exist?`. Se o arquivo falta, baixa de novo do motor e sobe antes de marcar `pronta` e confirmar.
- **O anexo que ficou sem arquivo recebe o novo com `update!`**, não `attach`: o `attach` que não salva devolve `nil` calado, e a gravação seria confirmada sem o arquivo.
- **Nenhuma promessa eterna no resumo.** `Resumo.visivel` mostra `nao_deu` ("Tentar de novo", que já existia) para o `fazendo` mais velho que a `TRAVA_TTL` (30 min), e para a gravação guardada há mais que isso sem resumo nenhum (`guardada_em`, novo na gravação). O `feito_ou_fazendo?` usa o mesmo critério, então o botão funciona onde aparece, e o pedido novo troca a `cadeia`: a tentativa agendada antes sai sem fazer nada e a conta não paga duas vezes.
- **O `ResumoJob` relê o estado já com a trava.** Antes, o "pronto" e a `cadeia` eram lidos antes de pegar a trava: o job que pegava a vez logo depois de outro terminar refazia o resumo, e a conta pagava duas vezes (achado do Codex, anterior a esta entrega). Com o "Tentar de novo" agora visível também durante as esperas, esse caminho ficou mais provável, então entrou aqui.
- **A gravação é guardada em MP3** (pedido do Rodrigo, 09/12/2026, no mesmo PR). O motor entrega OGG, que muita gente não consegue abrir no computador ou no celular ao baixar. O painel converte com o ffmpeg da imagem (`libmp3lame`, 96 kbps, estéreo sem `joint_stereo`, para cada lado ficar no seu canal: é assim que o resumo separa cliente e atendente). O sha256 conferido e confirmado ao motor continua sendo o do arquivo dele. Se a conversão falhar, nada é guardado nem confirmado: o job tenta de novo, e o motor repete o aviso. As gravações já guardadas continuam em OGG, e o resumo lê os dois formatos. A conversão tem `-timelimit 300` (segundos de CPU), menor que a trava de 10 min do job, para um ffmpeg travado não abrir um segundo job em paralelo (achado do Codex). A separação dos lados foi conferida com um tom só no canal esquerdo: depois do MP3, o direito ficou em -91 dB.
- **O caminho compartilhado de anexo de áudio fica igual.** `Enterprise::Concerns::Attachment` não mudou; WhatsApp oficial (Cloud direto e coexistência) e as demais entradas de áudio seguem como estão.

## O que ficou de fora

- **O cartão aberto não vira "Não deu" sozinho.** O servidor muda o estado na leitura; quem está com a conversa aberta vê a mudança ao reabrir ou recarregar.
- **A tentativa agendada para 1h ou 3h (falha passageira) aparece como "Não deu" depois de 30 min.** Tocar em "Tentar de novo" refaz na hora; sem o toque, o resumo aparece quando a tentativa agendada termina.
- **Blob órfão** quando o anexo falha depois do envio (validação). Não se apaga o blob no erro de propósito: o erro de um `after_commit` também sai do `create!` com o anexo já salvo, e apagar ali repetiria a perda.
- **Outros áudios que entram com `io:`** (WhatsApp oficial em `Whatsapp::IncomingMessageBaseService`, entre outros) continuam dependendo do `after_commit` para subir. O erro de hoje foi só na ligação WAHA; estender o envio antecipado a esses caminhos fica para uma Issue própria.
- **Conversão tolerante a erro de leitura:** o ffmpeg pode gerar um MP3 incompleto com sucesso se o OGG do motor tiver trecho corrompido. Não se compara a duração: o sha256 já garante que o arquivo é o do motor, e recusar faria a gravação nunca ser guardada.
- **As duas gravações de 09/12** só voltam se o motor ainda tiver os arquivos; conferência só leitura com a Orquestração.

## Validação

- RuboCop 1.75.6 (Ruby 3.4.4 no M4) nos arquivos Ruby alterados: sem ocorrências. A conversão (OGG → MP3 → os dois lados em mono) foi testada com o ffmpeg local no `spec/assets/sample.ogg`.
- RSpec só roda na CI (sem Ruby 3.4.13 local).
- Revisão: `/code-review` (4 achados menores, registrados acima) e Codex. O Codex apontou um spec que falharia (um blob sem arquivo e sem identificação quebra já na preparação; ele foi trocado pelo arquivo apagado do armazenamento depois de guardado) e a corrida de cobrança do `ResumoJob` (consertada).
