// #2897 — as recusas da carteira que têm nome. Quando o servidor recusa o que a
// tela pediu (422), a resposta traz só um código (`{ error: "<código>" }`), nunca
// o que a pessoa digitou. A fonte dá a essa falha o nome `RECUSADO` e guarda o
// código; a tela escolhe a frase do catálogo pelo código e, como ele, nunca
// repete o valor digitado.
export const RECUSADO = 'RECUSADO';
// O PDF passou do tamanho que a instalação aceita: a tela confere antes de
// enviar e o servidor responde o mesmo código.
export const ARQUIVO_GRANDE = 'arquivo_grande';

// #2901 (E8) — o que impediu a proposta de sair no "Enviar proposta": a
// proposta já saiu ou não está pronta, ou o envio não saiu (o cliente recusou
// mensagens, falta o WhatsApp, a mensagem não está aprovada, falta telefone ou
// nome, o card sumiu), ou não se sabe se ela chegou. Em todos, a cotação do
// seguro mudou: a gaveta relê.
const ENVIO_DA_PROPOSTA = [
  'proposta_ja_enviada',
  'proposta_incerta',
  'sem_proposta',
  'contato_recusou',
  'sem_caixa',
  'sem_modelo',
  'sem_telefone',
  'campo_vazio',
  'sem_card',
];

export const CODIGOS_DE_RECUSA = [
  'falta_numero',
  'falta_seguradora',
  'falta_termina',
  'termina_antes',
  'data_invalida',
  'valor_invalido',
  'tipo_desconhecido',
  'apolice_repetida',
  'ja_cancelado',
  'nao_cancelado',
  'arquivo_obrigatorio',
  'tipo',
  ARQUIVO_GRANDE,
  'sem_pdf',
  'pedido_invalido',
  // #2898 — os ajustes das renovações.
  'funil_desconhecido',
  'etapa_de_outro_funil',
  'dias_invalidos',
  'mensagens_invalidas',
  // #2898 — como a renovação termina ("Renovou", "Não renovou", "Desfazer").
  'sem_renovacao',
  'ja_tem_desfecho',
  'sem_desfecho',
  'motivo_desconhecido',
  'falta_texto',
  'texto_longo',
  // #2898 — a apólice nova do seguro que renovou.
  'anterior_desconhecida',
  'anterior_cancelada',
  'ja_tem_apolice_nova',
  'falta_tipo',
  'termina_antes_da_anterior',
  'apolice_de_outra_pessoa',
  'termo_ambiguo',
  'apolice_cancelada',
  // #2899 — a leitura de PDF: anexar e ver o que mudou, e trazer por PDFs.
  'leitura_desligada',
  'nao_e_apolice',
  'nao_deu_para_ler',
  'leitura_expirou',
  'leitura_nao_pronta',
  'leitura_fechada',
  'item_fechado',
  'campo_invalido',
  'nada_para_trazer',
  'nao_pode_desfazer',
  'lote_grande',
  // #2899 (E6.5) — o seguro de outra corretora.
  'seguro_de_fora_repetido',
  'nao_e_de_fora',
  // #2899 (E6.6) — seu seguro em palavras simples.
  'nao_deu_para_escrever',
  'sem_conversa',
  'fora_da_janela',
  // #4066 — o PDF guardado que está diferente do cadastro.
  'pdf_ja_conferido',
  'nada_para_desfazer',
  // #2900 (E7) — trazer do Agger.
  'agger_desligado',
  // #2901 (E8) — a cotação da renovação: os ajustes dela e "Enviar proposta".
  'cotacao_desligada',
  'escolha_invalida',
  'sem_agente_de_cotacao',
  'caixa_invalida',
  'caixa_distribui',
  ...ENVIO_DA_PROPOSTA,
  // #3043 (E8.1) — os dados do segurado no "Corrigir o seguro".
  'nascimento_invalido',
  'sexo_invalido',
  'cep_invalido',
  'placa_invalida',
  'bonus_invalido',
];

// O seguro mudou por outro caminho (outra pessoa, outra aba): o que a tela
// mostra já não vale, e ela relê o seguro depois de dizer o que houve.
const SEGURO_JA_MUDOU = [
  'ja_cancelado',
  'nao_cancelado',
  'sem_pdf',
  // #2898 — a renovação terminou, foi desfeita ou saiu do funil por outro
  // caminho; ou o seguro ganhou a apólice nova ou foi cancelado.
  'sem_renovacao',
  'ja_tem_desfecho',
  'sem_desfecho',
  'ja_tem_apolice_nova',
  'anterior_cancelada',
  // #4066 — outra pessoa já conferiu o PDF, ou ele já é outro.
  'pdf_ja_conferido',
  'nada_para_desfazer',
  // #2901 (E8) — a cotação foi desligada, ou a proposta saiu, sumiu ou não
  // saiu por outro caminho.
  'cotacao_desligada',
  ...ENVIO_DA_PROPOSTA,
];

export const codigoDaRecusa = falha =>
  falha?.name === RECUSADO && CODIGOS_DE_RECUSA.includes(falha.codigo)
    ? falha.codigo
    : '';

export const seguroJaMudou = codigo => SEGURO_JA_MUDOU.includes(codigo);

// #4066 — nestas não houve erro de ninguém: a tela só estava atrasada.
export const telaAtrasada = codigo =>
  ['pdf_ja_conferido', 'nada_para_desfazer'].includes(codigo);

// A chave da frase no catálogo; sem código conhecido, a frase de sempre de quem
// chamou (`padrao`).
export const chaveDaRecusa = (codigo, padrao) =>
  CODIGOS_DE_RECUSA.includes(codigo)
    ? `RELACIONAMENTOS_CARTEIRA.RECUSAS.${codigo.toUpperCase()}`
    : padrao;

// #2900 (E7) — na busca no Agger, as recusas da leitura ganham a frase da
// busca: a frase de sempre fala de PDF. As outras seguem as de sempre.
const RECUSAS_DO_AGGER = [
  'leitura_nao_pronta',
  'leitura_fechada',
  'nada_para_trazer',
  'nao_pode_desfazer',
];

export const chaveDaRecusaDoAgger = (codigo, padrao) =>
  RECUSAS_DO_AGGER.includes(codigo)
    ? `RELACIONAMENTOS_CARTEIRA.AGGER.RECUSAS.${codigo.toUpperCase()}`
    : chaveDaRecusa(codigo, padrao);
