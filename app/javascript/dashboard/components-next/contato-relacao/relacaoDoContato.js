// #2084/#2085 — "Este contato é": Interessado, Pessoa próxima (#4009), Parceiro do mercado ou Não é negócio.
//   ler(contactId)                      -> { relacao, cardsAbertos, podeEditar }
//     com a chave `agente_sabe_quem_fala`, também { marcadaEm, marcadaPor, perguntar, caixasComAgente }
//   gravar(contactId, relacao, opcoes)  -> { relacao, cardsArquivados, cardsNaoArquivados }
//     opcoes.arquivarCards: arquiva os cards abertos que a pessoa pode arquivar (o mesmo arquivamento do CRM).
//     opcoes.desfazer: volta ao contato que ninguém marcou; a resposta traz { perguntar }.
//     opcoes.marcaVista: a marcadaEm que a tela mostrava (null: ninguém marcou). Se já há outra, nada é gravado: { recusada: true }.
import CrmContatoRelacaoAPI from 'dashboard/api/crmContatoRelacao';

export const RELACAO = Object.freeze({
  INTERESSADO: 'interessado',
  PROXIMA: 'proxima',
  PARCEIRO: 'parceiro',
  NAO_E_NEGOCIO: 'nao_e_negocio',
});

// As opções da conta, na ordem da tela. "Pessoa próxima" só com a chave dela (useProximaLigada): sem a chave, o
// servidor recusa.
export const relacoesDaConta = comProxima =>
  Object.values(RELACAO).filter(
    relacao => comProxima || relacao !== RELACAO.PROXIMA
  );

// O rótulo e a dica de cada uma: PAINEL_DO_CONTATO.RELACAO.OPCOES.<chave>.ROTULO | DICA.
const CHAVE_I18N = {
  [RELACAO.INTERESSADO]: 'INTERESSADO',
  [RELACAO.PROXIMA]: 'PROXIMA',
  [RELACAO.PARCEIRO]: 'PARCEIRO',
  [RELACAO.NAO_E_NEGOCIO]: 'NAO_E_NEGOCIO',
};
export const chaveDoTexto = (relacao, parte) =>
  `PAINEL_DO_CONTATO.RELACAO.OPCOES.${CHAVE_I18N[relacao]}.${parte}`;

// Fora do funil: não vira card sozinho.
export const foraDoFunil = relacao => relacao !== RELACAO.INTERESSADO;

// O contato do store só traz `relacao` com a chave de pessoa próxima ligada.
export const ehProxima = contato => contato?.relacao === RELACAO.PROXIMA;

// Identifica a marca do contato do store: a relação e quando foi posta. "Não" não muda a relação, só o quando.
export const marcaDoContato = contato =>
  contato?.relacao && `${contato.relacao}:${contato.relacao_marcada_em || ''}`;

// Aviso entre as partes da tela (o painel e a pergunta na conversa): a relação do contato mudou.
//   emitter.emit(RELACAO_MUDOU, { contactId, origem })
export const RELACAO_MUDOU = 'contato_relacao_mudou';

export async function ler(contactId) {
  const { data } = await CrmContatoRelacaoAPI.show(contactId);
  return data;
}

export async function gravar(
  contactId,
  relacao,
  { arquivarCards = false, desfazer, marcaVista } = {}
) {
  const { data } = await CrmContatoRelacaoAPI.update(contactId, {
    relacao,
    arquivarCards,
    ...(desfazer && { desfazer }),
    ...(marcaVista !== undefined && { marcaVista }),
  });
  return data;
}
