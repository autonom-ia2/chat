// Quem falou no grupo, como o WhatsApp mostra (#3329): só o nome. Na mensagem de grupo, o
// conector do WAHA grava uma 1ª linha com o nome e o código da pessoa (waha,
// apps/chatwoot/consumers/waha/base.ts, buildChatWootMessage). São quatro formatos:
//   👥 *Ana (5511912345678@c.us)*   👥 *5511912345678@c.us*
//   👥 *Ana (123456789012345@lid)*  👥 *123456789012345@lid*
// `@c.us` traz o telefone; `@lid` é um código do WhatsApp, que não diz nada a quem atende.
// Só essa linha exata muda, e só na tela. O que o cliente digita nunca fica igual a ela: o
// conector grava o negrito dele com dois asteriscos.
import { unref } from 'vue';
import { useI18n } from 'vue-i18n';
import { MESSAGE_TYPES } from '../message/constants';
import { INICIO_DO_GRUPO } from './textoDoConector';
import { versoesAnteriores } from './marcasDaMensagem';
import { useCaixaDoConector } from './useCaixaDoConector';
import {
  nomeOuTelefone,
  soDigitosDoTelefone,
  telefoneLegivel,
} from './mais/telefoneDoPais';

const FIM_DO_GRUPO = '*';
const ANTES_DO_CODIGO = ' (';
const DEPOIS_DO_CODIGO = ')';
const SERVIDOR_DO_TELEFONE = '@c.us';
const SERVIDOR_DO_CODIGO = '@lid';

// { numero, telefone } de "5511912345678@c.us"; null quando não é um código do WhatsApp.
// `telefone` vem vazio quando o número não é de telefone.
const lerCodigo = codigo => {
  const servidor = [SERVIDOR_DO_TELEFONE, SERVIDOR_DO_CODIGO].find(fim =>
    codigo.endsWith(fim)
  );
  if (!servidor) return null;
  const numero = codigo.slice(0, -servidor.length);
  if (!numero || soDigitosDoTelefone(numero) !== numero) return null;
  const completo = `+${numero}`;
  const ehTelefone =
    servidor === SERVIDOR_DO_TELEFONE && telefoneLegivel(completo) !== completo;
  return { numero, telefone: ehTelefone ? completo : '' };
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
  return codigo && { nome: participante.slice(0, abre).trim(), ...codigo };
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
  // O próprio código no lugar do nome não é nome.
  const nome = quem.nome === quem.numero ? '' : quem.nome;
  const naTela = nomeOuTelefone(nome, quem.telefone) || semNome;
  const [antes, depois] = textoPuro
    ? [INICIO_DO_GRUPO.slice(0, -1), '']
    : [INICIO_DO_GRUPO, FIM_DO_GRUPO];
  return `${antes}${naTela}${depois}${texto.slice(linha.length)}`;
};

// O texto de uma mensagem para a tela. Só muda a recebida numa caixa WAHA; nota, enviada e as
// outras caixas voltam como estão. A mensagem vem com chaves do servidor ou em camelCase, ou é
// o contexto do balão (useMessageContext). `texto`: outro texto dela (tradução, versão antiga).
export const useTextoDoGrupo = opcoes => {
  const { t } = useI18n();
  const ehDoConector = useCaixaDoConector();

  return (mensagem, texto = unref(mensagem?.content)) => {
    const tipo = unref(mensagem?.messageType ?? mensagem?.message_type);
    const recebida =
      tipo === MESSAGE_TYPES.INCOMING && !unref(mensagem.private);
    const caixa = unref(mensagem?.inboxId ?? mensagem?.inbox_id);
    return recebida && ehDoConector(caixa)
      ? semCodigoNoGrupo(texto, t('CONVERSA_CANAL.GRUPO.SEM_NOME'), opcoes)
      : texto;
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
