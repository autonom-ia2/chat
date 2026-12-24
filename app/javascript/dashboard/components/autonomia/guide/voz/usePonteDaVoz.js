import { onBeforeUnmount, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';
import { useFraseDaEtapa } from '../useFraseDaEtapa';
import { useVozDoGuia } from './useVozDoGuia';

// A voz pede pelo mesmo caminho do texto (#4086): a fala entra na conversa escrita como pergunta, e a resposta que chega
// ali é a que a voz conta.
//
// `enviar`: o `sendMessage` do painel. `reenviar`: o "Tentar de novo" da mensagem que não saiu. `lugar`: a tela em que ela está agora. `podeEnviar`: nada impede uma mensagem agora. `andamento`: o que o Guia está
// fazendo e já escreveu no pedido em curso. `aoResponder`: a resposta chegou, para a tela acompanhar. Quem encerrou a
// voz enquanto esperava fica onde está.
export const usePonteDaVoz = ({
  enviar,
  reenviar,
  lugar: lugarDaTela,
  podeEnviar,
  andamento,
  aoResponder,
}) => {
  const { t, locale } = useI18n();
  const store = useAutonomiaGuideStore();
  const { messages } = store;
  const { abrir, fechar } = usePainelDoGuia();
  const { estado, ligarMotor, desligar, mostrarPasso, esquecerGuardados } =
    useVozDoGuia();
  const conta = useMapGetter('getCurrentAccountId');
  watch(conta, esquecerGuardados);
  const frase = useFraseDaEtapa(() => andamento.value);
  watch(frase, mostrarPasso, { immediate: true });

  // Os pedidos da voz sem resposta: { mensagem, juntoDe, andar, conversando, resolver, recusar }. `juntoDe`: o pedido em curso quando
  // ela falou. Só o servidor sabe se a fala entrou nele ou virou a pergunta seguinte, e conta depois (`pedidoJunto`).
  let esperando = [];
  const posicaoDe = id => messages.findIndex(item => item.id === id);
  // Ela falou com este trabalho em curso, e o servidor ainda não disse se a fala entrou nele.
  const semLugar = (pedido, { pedidoId }) =>
    pedido.juntoDe &&
    pedido.juntoDe === pedidoId &&
    !messages[posicaoDe(pedido.mensagem)].pedidoJunto;

  // Sem internet, a voz guarda o pedido e o manda de novo: vai o mesmo, para o servidor não fazer duas vezes e o balão que
  // não saiu não ficar para trás. `resposta`: ela mesma já mandou de novo, pelo balão.
  // -> [{ texto, mensagem, idDoEnvio, naoSaiu, resposta }]
  let deNovo = [];
  const recusar = (pedido, motivo, naoChegou, idDoEnvio) => {
    const { texto, mensagem } = pedido;
    // O que ela mandou de novo pelo balão ainda está na fila da voz: falhou outra vez, segue sendo o mesmo pedido.
    const naFila = deNovo.some(antes => antes.mensagem === mensagem);
    deNovo = deNovo.filter(antes => antes.mensagem !== mensagem);
    if (naoChegou && (estado.semRede || naFila))
      deNovo.push({
        texto,
        mensagem,
        idDoEnvio,
        naoSaiu: messages[posicaoDe(mensagem)].naoEnviada,
      });
    pedido.recusar(Object.assign(new Error(motivo), { naoChegou }));
  };

  const esperar = pedido =>
    new Promise((resolver, naoDeu) => {
      esperando.push({ ...pedido, resolver, recusar: naoDeu });
    });

  const responder = resposta => {
    const falhou = Boolean(resposta.repetir || resposta.retomar);
    // O "pare" que não chegou: só ele falhou, o pedido de antes continua.
    const soEla = falhou && store.temPendente();
    const ate = posicaoDe(resposta.id);
    const respondidos = esperando.filter(
      pedido =>
        posicaoDe(pedido.mensagem) < ate &&
        !semLugar(pedido, resposta) &&
        (!soEla || pedido.texto === resposta.repetir)
    );
    if (!respondidos.length) return;
    esperando = esperando.filter(pedido => !respondidos.includes(pedido));
    // Uma resposta para vários pedidos: quem conta é o último, que é o assunto de agora.
    const ultimo = respondidos.pop();
    respondidos.forEach(pedido => pedido.resolver(null));
    if (falhou) {
      recusar(
        ultimo,
        resposta.message.content,
        Boolean(resposta.repetir),
        resposta.idDoEnvio
      );
      return;
    }
    ultimo.resolver(resposta.message.content);
    if (ultimo.conversando()) aoResponder(resposta);
  };

  // A fala entrou num pedido cuja resposta já tinha chegado, e já foi contada.
  const jaRespondida = ({ mensagem, juntoDe }) => {
    const lugar = posicaoDe(mensagem);
    return (
      messages[lugar].pedidoJunto &&
      messages.slice(lugar).some(item => item.pedidoId === juntoDe)
    );
  };

  let vistas = new Set(messages.map(item => item.id));
  watch(
    () =>
      messages.map(
        item => `${item.id}:${item.pedidoJunto || ''}:${item.naoEnviada || ''}`
      ),
    () => {
      const novas = messages.filter(item => !vistas.has(item.id));
      const [primeira] = vistas;
      if (primeira && posicaoDe(primeira) < 0) esquecerGuardados();
      vistas = new Set(messages.map(item => item.id));
      // A conversa da tela mudou: ninguém mais vai responder ao que era da outra.
      esperando
        .filter(pedido => !vistas.has(pedido.mensagem))
        .forEach(pedido => pedido.resolver(null));
      esperando = esperando.filter(pedido => vistas.has(pedido.mensagem));
      deNovo = deNovo.filter(({ mensagem }) => vistas.has(mensagem));
      const naoSaiu = ({ mensagem }) =>
        messages[posicaoDe(mensagem)].naoEnviada;
      deNovo
        .filter(
          pedido => pedido.naoSaiu && !pedido.resposta && !naoSaiu(pedido)
        )
        .forEach(pedido => {
          pedido.resposta = esperar({
            texto: pedido.texto,
            mensagem: pedido.mensagem,
            juntoDe: store.pendente()?.id,
            conversando: () => false,
          });
          pedido.resposta.catch(() => {});
        });
      const perdidos = esperando.filter(naoSaiu);
      esperando = esperando.filter(pedido => !naoSaiu(pedido));
      perdidos.forEach(pedido =>
        recusar(pedido, t('AUTONOMIA_GUIDE.NOT_SENT'), true)
      );
      novas
        .filter(item => item.message_type === 'assistant' && !item.aviso)
        .forEach(responder);
      esperando.filter(jaRespondida).forEach(pedido => pedido.resolver(null));
      esperando = esperando.filter(pedido => !jaRespondida(pedido));
    }
  );

  watch(
    () => [frase.value, andamento.value?.texto],
    () => {
      if (!andamento.value) return;
      const trabalho = { pedidoId: store.pendente()?.id };
      const daqui = esperando.filter(pedido => !semLugar(pedido, trabalho));
      daqui[daqui.length - 1]?.andar?.({
        frase: andamento.value.etapa ? frase.value : '',
        texto: andamento.value.texto,
      });
    }
  );

  // Onde ela falou: a conta e a conversa. A conversa guardada que termina de abrir é a mesma, e não outra.
  const lugarDeAgora = () => {
    const daConta = conta.value;
    const primeira = messages[0]?.id;
    return () =>
      conta.value === daConta && (!primeira || messages[0]?.id === primeira);
  };

  // -> `false` quando ela já está em outro lugar.
  const vezDeEnviar = aindaAqui =>
    new Promise(pode => {
      if (!aindaAqui() || podeEnviar()) {
        pode(aindaAqui());
        return;
      }
      const parar = watch([podeEnviar, aindaAqui], ([sim, aqui]) => {
        if (!sim && aqui) return;
        parar();
        pode(aindaAqui());
      });
    });

  // -> `false` quando o painel não aceitou.
  const mandar = (texto, antes, lugar) => {
    if (!antes) return enviar(texto, { lugar });
    if (!antes.naoSaiu)
      return enviar(texto, { idDoEnvio: antes.idDoEnvio, lugar });
    reenviar(messages[posicaoDe(antes.mensagem)]);
    return true;
  };

  const enviarJa = async (texto, andar, conversando, lugar) => {
    const antes = deNovo.find(pedido => pedido.texto === texto);
    deNovo = deNovo.filter(pedido => pedido !== antes);
    if (antes?.resposta) return antes.resposta;
    const juntoDe = store.pendente()?.id;
    if (!mandar(texto, antes, lugar)) throw new Error('');
    const daPessoa = messages.filter(item => item.message_type === 'user');
    return esperar({
      mensagem: daPessoa[daPessoa.length - 1].id,
      juntoDe,
      texto,
      andar,
      conversando,
    });
  };

  // Um de cada vez: o seguinte só sai quando o painel já aceita outro.
  let vez = Promise.resolve();
  const perguntar = (texto, andar, conversando, lugar) => {
    const aindaAqui = lugarDeAgora();
    return new Promise((resolver, naoDeu) => {
      vez = vez.then(async () => {
        if (await vezDeEnviar(aindaAqui))
          enviarJa(texto, andar, conversando, lugar).then(resolver, naoDeu);
        else resolver(null);
      });
    });
  };

  ligarMotor({
    perguntar,
    lugar: lugarDaTela,
    conversaId: store.conversaAtual,
    idioma: () => locale.value,
    abrirPainel: abrir,
    fecharPainel: fechar,
  });
  onBeforeUnmount(desligar);
};
