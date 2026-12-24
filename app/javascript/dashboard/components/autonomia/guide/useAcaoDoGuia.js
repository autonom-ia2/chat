import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import {
  useAutonomiaGuideStore,
  motivoUtilizavel,
} from 'dashboard/store/modules/autonomiaGuide';
import { avisarContaMudou } from './contaMudou';

// Estados em que a ação está parada e pode (re)começar. "cancelada" entra aqui
// de propósito: "Agora não" não destrói nada — nada foi executado —, e deixá-lo
// definitivo obrigava a pessoa a reescrever a pergunta inteira só para voltar
// atrás. O texto de cancelamento continua visível, então o cartão não finge que
// o clique não aconteceu.
const ESTADOS_PARADOS = ['aguardando', 'cancelada'];

// #4085 — a próxima ação aparece com os botões no lugar dos da anterior. O segundo
// toque de um toque duplo cairia nela, e ela não tem desfazer.
const TOQUE_DUPLO_MS = 600;
const acabouDeChegar = ({ chegouEm }) =>
  Boolean(chegouEm) && Date.now() - chegouEm < TOQUE_DUPLO_MS;

const podeConfirmar = estado => ESTADOS_PARADOS.includes(estado);
const mostraBotoes = estado => podeConfirmar(estado) || estado === 'executando';

// #4083 — a internet caiu depois do toque, ou o servidor parou no meio: ninguém
// sabe se a ação foi feita. Dizer "não consegui" faria a pessoa pedir de novo, e
// o cliente receberia a mensagem duas vezes. O mesmo pedido volta sozinho até o
// servidor dizer. A soma passa dos 30 s em que a trava dele segura um pedido.
const ESPERAS_MS = [1000, 2000, 4000, 8000, 15000, 15000];
const SEM_CERTEZA = 'sem_certeza';
// `comecou`: a conversa reaberta com a ação no meio do caminho.
const SEM_DESFECHO = [SEM_CERTEZA, 'comecou'];
const SEM_RESPOSTA = new Error('sem resposta');
// Os 409 com resposta. O outro é "ainda está sendo feito".
const COM_DESFECHO = ['feita', 'nao_feita', 'cancelada', SEM_CERTEZA];

// Na repetição já houve um envio: um 429 ou uma sessão vencida no caminho não
// diz no que ele deu. Só o Guia diz, com o `acao_estado`.
const aindaNaoSeSabe = (erro, repeticao) => {
  if (!erro?.response) return true;
  const { status, data } = erro.response;
  if (repeticao && !data?.acao_estado) return true;
  if (status === 409) return !COM_DESFECHO.includes(data?.acao_estado);
  return status >= 500;
};

// Sem rede, espera ela voltar em vez de gastar as tentativas.
const esperar = prazo =>
  new Promise(pronto => {
    if (navigator.onLine) setTimeout(pronto, prazo);
    else window.addEventListener('online', pronto, { once: true });
  });

// O cartão da ação que pede confirmação (#4084): o que ele mostra em cada estado
// e a execução. `aoConfirmar` recebe o nome da ação feita.
export function useAcaoDoGuia({ aoConfirmar }) {
  const { t } = useI18n();
  const accountId = useMapGetter('getCurrentAccountId');
  const store = useAutonomiaGuideStore();
  // Os cartões em que o último toque da pessoa foi "Não".
  const recusadas = new Set();

  // O cartão da ação é o único lugar onde o desfecho aparece. Quando ele já não
  // existe — a pessoa trocou de conta ou clicou em "Nova conversa" durante os
  // segundos da execução —, a ação JÁ rodou no servidor e o resultado não pode
  // simplesmente sumir: vira alerta.
  const entregarDesfecho = ({
    conta,
    id,
    estado,
    resultado,
    tela = null,
    avisoSeSumiu,
  }) => {
    const mesmaConta = accountId.value === conta;
    if (mesmaConta && store.marcarAcao(id, estado, resultado, tela)) return;
    useAlert(avisoSeSumiu);
  };

  // O "Não" volta sozinho enquanto a rede não deixar chegar, ou enquanto a mesma
  // ação, confirmada em outra aba, ainda estiver sendo feita. Ele nunca executa nada.
  const guardarONao = async (item, conta, tentativa = 0) => {
    // A pessoa mudou de ideia ou de conta.
    const parou = () =>
      item.acaoEstado !== 'cancelada' || accountId.value !== conta;
    if (parou()) return;
    let desfecho = {};
    try {
      const resposta = await AutonomiaGuideAPI.recusarAcao(item.pedidoId);
      desfecho = resposta?.data || {};
    } catch (erro) {
      desfecho = { semResposta: aindaNaoSeSabe(erro) };
    }
    if (parou()) return;
    if (desfecho.acao_estado === 'feita') {
      store.marcarAcao(item.id, 'feita', desfecho.mensagem);
      avisarContaMudou([item.acao.nome]);
      aoConfirmar(item.acao.nome);
      return;
    }
    const sendoFeita = desfecho.acao_estado === 'comecou';
    if (sendoFeita) store.conferindoAcao(item.id);
    if (!sendoFeita && !desfecho.semResposta) {
      store.marcarAcao(item.id, 'cancelada');
      return;
    }
    if (tentativa >= ESPERAS_MS.length) {
      // O servidor parou no meio da ação: a tela confere, como na conversa reaberta.
      if (item.acaoConferindo) store.marcarAcao(item.id, 'comecou');
      return;
    }
    const semRede = !navigator.onLine;
    await esperar(ESPERAS_MS[tentativa]);
    await guardarONao(item, conta, semRede ? tentativa : tentativa + 1);
  };

  // Manda o pedido e, enquanto ninguém souber o desfecho, volta com o mesmo
  // `pedidoId`. Sem ele, o servidor não tem como saber que é o mesmo: não repete.
  const executar = async (id, pedido, conta, tentativa = 0) => {
    try {
      // Conferir depois de um "Não" guarda o "Não" antes: se a outra aba acabou de
      // ver que nada foi feito, a repetição não pode fazer.
      if (pedido.recusada) await AutonomiaGuideAPI.recusarAcao(pedido.pedidoId);
      return await AutonomiaGuideAPI.executarAcao(pedido);
    } catch (erro) {
      const acabou = !pedido.pedidoId || tentativa >= ESPERAS_MS.length;
      // O servidor só tem o "Não" de antes: o "Sim" que veio depois se perdeu no
      // caminho, e vai de novo.
      const faltaOSim =
        pedido.mudouDeIdeia &&
        erro?.response?.data?.acao_estado === 'cancelada';
      if (!faltaOSim && !aindaNaoSeSabe(erro, pedido.repeticao)) throw erro;
      if (acabou) throw SEM_RESPOSTA;
      store.conferindoAcao(id);
      const semRede = !navigator.onLine;
      await esperar(ESPERAS_MS[tentativa]);
      // O endereço da chamada é o da conta aberta agora: em outra conta, para.
      if (accountId.value !== conta) throw SEM_RESPOSTA;
      return executar(
        id,
        { ...pedido, repeticao: !faltaOSim },
        conta,
        semRede ? tentativa : tentativa + 1
      );
    }
  };

  // Do envio ao desfecho no cartão. `repeticao`: já houve um envio, e a tela só
  // quer saber no que deu.
  const levarAteOFim = async (item, { repeticao = false } = {}) => {
    // Mesma proteção de conta que o chat tem: a resposta pode levar segundos, e
    // o desfecho não pode cair na conversa de outra conta.
    const conta = accountId.value;
    const mudouDeIdeia = item.acaoEstado === 'cancelada';
    const recusada = recusadas.has(item.id);
    store.marcarAcao(item.id, 'executando');
    if (repeticao) store.conferindoAcao(item.id);
    try {
      const { data } = await executar(
        item.id,
        {
          acao: item.acao.nome,
          dados: item.acao.dados,
          pedidoId: item.pedidoId,
          ...(repeticao && { repeticao }),
          ...(mudouDeIdeia && { mudouDeIdeia }),
          ...(recusada && { recusada }),
        },
        conta
      );
      avisarContaMudou([item.acao.nome]);
      entregarDesfecho({
        conta,
        id: item.id,
        estado: 'feita',
        resultado: data.mensagem,
        avisoSeSumiu: t('AUTONOMIA_GUIDE.ACTION.LOST'),
      });
      aoConfirmar(item.acao.nome);
    } catch (error) {
      // #861 — já foi feita em outra aba ou aparelho: o servidor não repete e
      // devolve o resultado guardado. O cartão mostra feita, sem botões.
      const corpo = error?.response?.data;
      if (corpo?.acao_estado === 'feita') {
        entregarDesfecho({
          conta,
          id: item.id,
          estado: 'feita',
          resultado: corpo.mensagem,
          avisoSeSumiu: t('AUTONOMIA_GUIDE.ACTION.LOST'),
        });
        // Feita em outra aba também mudou o registro: a tela que o mostra relê.
        avisarContaMudou([item.acao.nome]);
        aoConfirmar(item.acao.nome);
        return;
      }
      // #4083 — com certeza não foi feita: os botões voltam, com a frase.
      if (corpo?.acao_estado === 'nao_feita') {
        if (recusada && store.marcarAcao(item.id, 'cancelada')) {
          guardarONao(item, conta);
          return;
        }
        entregarDesfecho({
          conta,
          id: item.id,
          estado: 'aguardando',
          resultado: corpo.error,
          avisoSeSumiu: corpo.error,
        });
        return;
      }
      // Em outra aba a pessoa disse "Não" antes de este "Sim" chegar: fica o "Não".
      if (corpo?.acao_estado === 'cancelada') {
        entregarDesfecho({
          conta,
          id: item.id,
          estado: 'cancelada',
          avisoSeSumiu: t('AUTONOMIA_GUIDE.ACTION.CANCELLED'),
        });
        return;
      }
      // Nem o servidor sabe, ou ele não respondeu até o fim das tentativas: a
      // frase simples e o botão de onde a pessoa vê.
      if (corpo?.acao_estado === SEM_CERTEZA || error === SEM_RESPOSTA) {
        const frase = t('AUTONOMIA_GUIDE.ACTION.NOT_SURE');
        entregarDesfecho({
          conta,
          id: item.id,
          estado: SEM_CERTEZA,
          resultado: frase,
          tela: corpo?.tela,
          avisoSeSumiu: frase,
        });
        return;
      }
      const texto =
        motivoUtilizavel(corpo?.error) ||
        t('AUTONOMIA_GUIDE.ACTION.FAILED_GENERIC');
      entregarDesfecho({
        conta,
        id: item.id,
        estado: 'falhou',
        resultado: texto,
        // Aqui a ação não rodou, então o aviso é o próprio motivo da falha —
        // dizer "executou mas você saiu" seria mentira.
        avisoSeSumiu: texto,
      });
    }
  };

  // A execução acontece aqui, e só aqui: depois de a pessoa ler a descrição e
  // clicar em confirmar. O backend recusa de novo o que estiver fora do catálogo.
  //
  // Porta de entrada única: `marcarAcao` muda o estado de forma síncrona, então
  // o segundo clique de um duplo-clique já encontra 'executando' e volta sem
  // disparar um segundo POST. Antes, dois cliques criavam dois registros.
  const confirmarAcao = item => {
    if (!podeConfirmar(item.acaoEstado) || acabouDeChegar(item))
      return undefined;
    recusadas.delete(item.id);
    return levarAteOFim(item);
  };

  // O "Não". O servidor guarda, para a conversa reaberta não perguntar de novo; se
  // ele não souber, a pessoa só revê o cartão. Se ela já tinha dito "Sim" em outra
  // aba, o cartão mostra no que deu, em vez de dizer que não foi feito.
  const recusarAcao = item => {
    if (acabouDeChegar(item)) return;
    recusadas.add(item.id);
    store.marcarAcao(item.id, 'cancelada');
    if (item.pedidoId) guardarONao(item, accountId.value);
  };

  // Já houve um envio e o cartão não tem desfecho: pergunta ao servidor no que deu.
  const conferirAcao = item =>
    SEM_DESFECHO.includes(item.acaoEstado)
      ? levarAteOFim(item, { repeticao: true })
      : undefined;

  return { mostraBotoes, confirmarAcao, recusarAcao, conferirAcao };
}
