// Quem falou no grupo, como o WhatsApp mostra (#3329): só o nome. Na mensagem de grupo, o
// conector do WAHA grava uma 1ª linha com o nome e o código da pessoa (waha,
// apps/chatwoot/consumers/waha/base.ts, buildChatWootMessage). São quatro formatos:
//   👥 *Ana (5511912345678@c.us)*   👥 *5511912345678@c.us*
//   👥 *Ana (123456789012345@lid)*  👥 *123456789012345@lid*
// `@c.us` traz o telefone; `@lid` é um código do WhatsApp, que não diz nada a quem atende.
// Só essa linha exata muda, e só na tela. O negrito que a pessoa digita não se confunde com ela:
// o conector o grava com dois asteriscos.
// No texto embaixo dela, quem foi marcado também aparece pelo nome (marcar-no-grupo/marcacoes.js).
import { unref } from 'vue';
import { useI18n } from 'vue-i18n';
import { MESSAGE_TYPES } from '../message/constants';
import { INICIO_DO_GRUPO } from './textoDoConector';
import { versoesAnteriores } from './marcasDaMensagem';
import { comNomes } from './marcar-no-grupo/marcacoes';
import { ehEcoDoCelular } from './ecoDoCelular';
import { useCaixaDoConector } from './useCaixaDoConector';
import {
  nomeEhTelefone,
  soDigitosDoTelefone as soDigitos,
  telefoneLegivel,
} from './mais/telefoneDoPais';

const FIM_DO_GRUPO = '*';
const ANTES_DO_CODIGO = ' (';
const DEPOIS_DO_CODIGO = ')';
const SERVIDOR_DO_TELEFONE = '@c.us';
const SERVIDOR_DO_CODIGO = '@lid';
// O aviso que o conector grava como nota quando não consegue trazer a mensagem. Em grupo, ele
// vem embaixo da mesma linha. O começo é igual em todos os idiomas do conector.
const AVISOS_DO_CONECTOR = ['⚠️ **', '🖼️⚠️ **'];
// Letras que ocupam lugar e não aparecem: um nome só com elas não mostra ninguém.
const INVISIVEIS = [
  [0x00ad, 0x00ad],
  [0x115f, 0x1160],
  [0x200b, 0x200f],
  [0x202a, 0x202e],
  [0x2060, 0x206f],
  [0x2800, 0x2800],
  [0x3164, 0x3164],
  [0xffa0, 0xffa0],
];
// O celular do Brasil que o WhatsApp guarda sem o nono dígito: 55, DDD e 8 números.
const BRASIL = '55';
const TAMANHO_SEM_O_NONO = 12;

const invisivel = letra => {
  const codigo = letra.codePointAt(0);
  return INVISIVEIS.some(([de, ate]) => codigo >= de && codigo <= ate);
};
const apareceNaTela = nome =>
  [...nome].some(letra => letra.trim() && !invisivel(letra));

// Vazio quando o número não é de telefone.
const formatarTelefone = numero => {
  if (numero.startsWith(BRASIL) && numero.length === TAMANHO_SEM_O_NONO) {
    return `+${BRASIL} ${numero.slice(2, 4)} ${numero.slice(4, 8)}-${numero.slice(8)}`;
  }
  const legivel = telefoneLegivel(`+${numero}`);
  return legivel === `+${numero}` ? '' : legivel;
};

// { numero, telefone } de "5511912345678@c.us"; null quando não é um código do WhatsApp.
// `telefone` vem vazio quando o número não é de telefone.
const lerCodigo = codigo => {
  const servidor = [SERVIDOR_DO_TELEFONE, SERVIDOR_DO_CODIGO].find(fim =>
    codigo.endsWith(fim)
  );
  if (!servidor) return null;
  const numero = codigo.slice(0, -servidor.length);
  if (!numero || soDigitos(numero) !== numero) return null;
  const telefone =
    servidor === SERVIDOR_DO_TELEFONE ? formatarTelefone(numero) : '';
  return { numero, telefone };
};

// { nome, numero, telefone } do que o conector pôs entre os asteriscos; null se não é dele.
const lerParticipante = participante => {
  const sozinho = lerCodigo(participante);
  if (sozinho) return { nome: '', ...sozinho };
  const abre = participante.lastIndexOf(ANTES_DO_CODIGO);
  if (abre < 0 || !participante.endsWith(DEPOIS_DO_CODIGO)) return null;
  const codigo = lerCodigo(
    participante.slice(abre + ANTES_DO_CODIGO.length, -DEPOIS_DO_CODIGO.length)
  );
  if (!codigo) return null;
  const nome = participante.slice(0, abre).trim();
  // O próprio número no lugar do nome não é nome.
  const ehONumero =
    nome === codigo.numero ||
    (nomeEhTelefone(nome) && soDigitos(nome) === codigo.numero);
  return { nome: apareceNaTela(nome) && !ehONumero ? nome : '', ...codigo };
};

// O texto com o nome no lugar do código. Sem nome, o telefone; sem os dois, `semNome`.
// `textoPuro`: para onde o texto aparece sem formatação, sem os asteriscos do conector.
export const semCodigoNoGrupo = (
  texto,
  semNome,
  { textoPuro = false } = {}
) => {
  if (typeof texto !== 'string' || !texto.startsWith(INICIO_DO_GRUPO)) {
    return texto;
  }
  const [linha] = texto.split('\n', 1);
  if (!linha.endsWith(FIM_DO_GRUPO)) return texto;
  const quem = lerParticipante(
    linha.slice(INICIO_DO_GRUPO.length, -FIM_DO_GRUPO.length)
  );
  if (!quem) return texto;
  const naTela = quem.nome || quem.telefone || semNome;
  const [antes, depois] = textoPuro
    ? [INICIO_DO_GRUPO.slice(0, -1), '']
    : [INICIO_DO_GRUPO, FIM_DO_GRUPO];
  return `${antes}${naTela}${depois}${texto.slice(linha.length)}`;
};

// A nota que o próprio conector escreveu: depois da 1ª linha vem o aviso dele.
const ehAvisoDoConector = texto => {
  const [, ...resto] = String(texto || '').split('\n');
  const escrito = resto.join('\n').trimStart();
  return AVISOS_DO_CONECTOR.some(aviso => escrito.startsWith(aviso));
};

// O texto de uma mensagem para a tela. Só muda, numa caixa WAHA, a recebida, a nota com o aviso do
// conector e, na mandada pelo celular, o nome de quem foi marcado; nota da equipe, escrita no
// painel e as outras caixas voltam como estão. A mensagem vem com
// chaves do servidor ou em camelCase, ou é o contexto do balão (useMessageContext). `texto`: outro
// texto dela (tradução, versão antiga).
export const useTextoDoGrupo = opcoes => {
  const { t } = useI18n();
  const ehDoConector = useCaixaDoConector();

  return (mensagem, texto = unref(mensagem?.content)) => {
    const tipo = unref(mensagem?.messageType ?? mensagem?.message_type);
    const privada = unref(mensagem?.private);
    const atributos = unref(
      mensagem?.contentAttributes ?? mensagem?.content_attributes
    );
    const doCelular =
      !privada && tipo === MESSAGE_TYPES.OUTGOING && ehEcoDoCelular(atributos);
    const comQuemFalou = privada
      ? ehAvisoDoConector(texto)
      : tipo === MESSAGE_TYPES.INCOMING;
    const caixa = unref(mensagem?.inboxId ?? mensagem?.inbox_id);
    if (!(doCelular || comQuemFalou) || !ehDoConector(caixa)) return texto;
    return comNomes(
      comQuemFalou
        ? semCodigoNoGrupo(texto, t('CONVERSA_CANAL.GRUPO.SEM_NOME'), opcoes)
        : texto,
      atributos?.whatsappMentions ?? atributos?.whatsapp_mentions
    );
  };
};

// As versões anteriores de uma mensagem editada, com o mesmo cuidado. Aparecem sem formatação.
export const useVersoesDoGrupo = () => {
  const textoDoGrupo = useTextoDoGrupo({ textoPuro: true });
  return mensagem =>
    versoesAnteriores(unref(mensagem.contentAttributes)).map(versao => ({
      ...versao,
      content: textoDoGrupo(mensagem, versao.content),
    }));
};
