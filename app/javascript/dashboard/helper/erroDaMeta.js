// chat#1655: erro de envio da Meta (WhatsApp Cloud) em linguagem simples no balão.
// O texto vem de `content_attributes.external_error`, nos formatos "131042: título",
// "(#132001) mensagem" ou "(#100/33) mensagem" (código/subcódigo, #3980). A frase é
// escolhida pelo número do código, nunca pelo texto.

const NAMESPACE = 'ERRO_DA_META';
const DESCONHECIDO = 'DESCONHECIDO';
const CANAL_DESCONECTADO = 'CANAL_DESCONECTADO';

const CHAVE_POR_CODIGO = {
  131042: 'SEM_PAGAMENTO',
  131047: 'PASSOU_24_HORAS',
  131026: 'NUMERO_NAO_RECEBE',
  131049: 'LIMITE_PROPAGANDA',
  131050: 'CLIENTE_RECUSOU_PROPAGANDA',
  131051: 'TIPO_NAO_SUPORTADO',
  131053: 'ARQUIVO_RECUSADO',
  130472: 'TESTE_DA_META',
  368: 'CONTA_BLOQUEADA',
  131031: 'CONTA_BLOQUEADA',
  131048: 'LIMITE_SPAM',
  131056: 'MUITAS_PARA_O_MESMO',
  190: CANAL_DESCONECTADO,
  '100/33': CANAL_DESCONECTADO,
  133010: CANAL_DESCONECTADO,
  132000: 'MODELO_CAMPOS_VAZIOS',
  132001: 'MODELO_NAO_EXISTE',
  132005: 'MODELO_TEXTO_GRANDE',
  132007: 'MODELO_RECUSADO',
  132012: 'MODELO_FORMATO_ERRADO',
  132015: 'MODELO_PAUSADO',
  132016: 'MODELO_DESLIGADO',
};

// Erros em que reenviar a mesma mensagem não adianta.
const SEM_REENVIO = ['131047', '131050', '132016'];

export const CODIGOS_CONHECIDOS = Object.keys(CHAVE_POR_CODIGO);
export const CHAVES = [
  ...new Set([...Object.values(CHAVE_POR_CODIGO), DESCONHECIDO]),
];

// Sem os parênteses da Meta, menos de 3 dígitos ("10:30 …", "3: …") não é código.
const MIN_DIGITOS = 3;

const soDigitos = texto =>
  texto.length > 0 && [...texto].every(c => c >= '0' && c <= '9');

export const codigoDoErro = texto => {
  const limpo = (texto || '').trim();
  if (limpo.startsWith('(#')) {
    const fim = limpo.indexOf(')');
    const trecho = fim > 2 ? limpo.slice(2, fim) : '';
    return trecho.split('/').every(soDigitos) ? trecho : null;
  }
  const trecho = limpo.split(':')[0].trim();
  return trecho.length >= MIN_DIGITOS && soDigitos(trecho) ? trecho : null;
};

/**
 * @param {string} texto - `external_error` da mensagem
 * @param {boolean} ehWhatsapp - a caixa é `Channel::Whatsapp`
 * @returns {{ chave: string|null, detalhe: string, podeReenviar: boolean, canalDesconectado: boolean }}
 *   `chave` é o prefixo i18n (com `.O_QUE` e `.FAZER`); null deixa a tela como antes.
 *   `canalDesconectado`: o número perdeu a conexão com a Meta; a saída é reconectar o canal.
 */
export const erroDaMeta = (texto, ehWhatsapp) => {
  const detalhe = texto || '';
  const codigo = ehWhatsapp ? codigoDoErro(detalhe) : null;
  if (!codigo) {
    return {
      chave: null,
      detalhe,
      podeReenviar: true,
      canalDesconectado: false,
    };
  }

  const nome = CHAVE_POR_CODIGO[codigo] || DESCONHECIDO;
  return {
    chave: `${NAMESPACE}.${nome}`,
    detalhe,
    podeReenviar: !SEM_REENVIO.includes(codigo),
    canalDesconectado: nome === CANAL_DESCONECTADO,
  };
};
