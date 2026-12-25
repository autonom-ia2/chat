import { nextTick, onBeforeUnmount, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';
import { useFraseDaEtapa } from '../useFraseDaEtapa';
import { useVozDoGuia } from './useVozDoGuia';

// Um envio que não termina nisto não prende os pedidos seguintes: a resposta fica escrita.
const ESPERA_DO_BALAO_MS = 30000;

// A voz pede pelo mesmo caminho do texto (#4086): a fala entra na conversa escrita como pergunta, e a resposta que chega
// ali é a que a voz conta.
//
// `enviar`: o `sendMessage` do painel. `reenviar`: o "Tentar de novo" da mensagem que não saiu; `tentarDeNovo`: o da
// resposta que falhou. `lugar`: a tela em que ela está agora. `podeEnviar`: nada impede uma mensagem agora. `andamento`: o que o Guia está
// fazendo e já escreveu no pedido em curso. `aoResponder`: a resposta chegou, para a tela acompanhar. Quem encerrou a
// voz enquanto esperava fica onde está.
export const usePonteDaVoz = ({
  enviar,
  reenviar,
  tentarDeNovo,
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
  // O pedido que uma resposta atende, mesmo que ela tenha se perdido no caminho.
  const atendido = ({ pedidoId, retomar }) => pedidoId || retomar?.id;
  // Ela falou com este trabalho em curso, e a fala não entrou nele, ou o servidor ainda não disse. O pedido que foi de
  // novo pode ser o próprio trabalho: a primeira ida tinha chegado.
  const semLugar = ({ mensagem, juntoDe }, resposta) => {
    if (!juntoDe || juntoDe !== atendido(resposta)) return false;
    const { trabalho, idDoEnvio } = messages[posicaoDe(mensagem)];
    return ![trabalho, idDoEnvio].includes(juntoDe);
  };

  const esperar = pedido =>
    new Promise((resolver, naoDeu) => {
      const { idDoEnvio, pedidoDaPergunta } =
        messages[posicaoDe(pedido.mensagem)];
      esperando.push(
        Object.assign(pedido, {
          numero: idDoEnvio || pedidoDaPergunta,
          quedas: estado.quedas,
          resolver,
          recusar: naoDeu,
        })
      );
    });

  // Sem internet, a voz guarda o pedido e pede de novo quando ela volta. O painel também manda sozinho o que se perdeu
  // (#4189), e a pessoa pode tocar em "Tentar de novo". Quem chegar primeiro manda, com o mesmo número e no mesmo balão;
  // aos outros resta esperar a resposta. `falha`: o aviso de que não se sabe se chegou, na tela até o pedido ir outra
  // vez. `naoSaiu`: o balão é que diz que não foi. `resposta`: já foi outra vez, e `espera` é quem a espera.
  // -> [{ texto, mensagem, idDoEnvio, falha, naoSaiu, resposta, espera }]
  let deNovo = [];
  // A internet caiu depois que ele saiu, mesmo que já tenha voltado.
  const pegouQueda = ({ quedas }) =>
    estado.semRede || !navigator.onLine || estado.quedas !== quedas;
  // Vai com o erro (`antes`) o que a voz deve pedir de novo, e volta com o pedido: a mesma frase dita outra vez é outro.
  const recusar = (pedido, motivo, naoChegou, falha) => {
    const { texto, mensagem } = pedido;
    // O que ela mandou de novo pelo balão ainda está na fila da voz: falhou outra vez, segue sendo o mesmo pedido.
    let antes = deNovo.find(item => item.mensagem === mensagem);
    if (naoChegou && (antes || pegouQueda(pedido))) {
      const { naoEnviada, idDoEnvio } = messages[posicaoDe(mensagem)];
      if (!antes) {
        antes = { texto, mensagem };
        deNovo.push(antes);
      }
      Object.assign(antes, {
        idDoEnvio,
        falha,
        naoSaiu: naoEnviada,
        resposta: null,
      });
    }
    // O que o servidor disse que falhou não vai de novo: a fila segue.
    pedido.recusar(
      Object.assign(new Error(motivo), { antes: naoChegou ? antes : null })
    );
  };

  // Não se sabe se o pedido chegou, ou a resposta se perdeu. Se a internet já tinha voltado, o painel o manda de novo
  // neste instante: aí ele não falhou, e a voz continua esperando.
  const conferirFalha = async (pedido, resposta) => {
    await nextTick();
    if (posicaoDe(pedido.mensagem) < 0) pedido.resolver(null);
    else if (posicaoDe(resposta.id) < 0)
      esperando.push(Object.assign(pedido, { quedas: estado.quedas }));
    else recusar(pedido, resposta.message.content, true, resposta.id);
  };

  // Os pedidos cuja resposta a voz já recebeu: ela conta uma vez só.
  const contados = new Set();
  const concluir = (pedido, resposta) => {
    if (resposta.idDoEnvio || resposta.retomar) {
      conferirFalha(pedido, resposta);
      return;
    }
    contados.add(resposta.pedidoId);
    if (resposta.repetir) {
      recusar(pedido, resposta.message.content, false);
      return;
    }
    pedido.resolver(resposta.message.content);
    if (pedido.conversando()) aoResponder(resposta);
  };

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
    concluir(ultimo, resposta);
  };

  // A resposta chegou à tela antes de o servidor dizer onde a fala entrou: ela já está abaixo, e outra não vem.
  const jaNaTela = ({ mensagem }) => {
    const lugar = posicaoDe(mensagem);
    if (lugar < 0) return undefined;
    const { trabalho, idDoEnvio, pedidoDaPergunta } = messages[lugar];
    const dela = [trabalho, idDoEnvio, pedidoDaPergunta].filter(Boolean);
    return messages
      .slice(lugar)
      .find(
        item =>
          item.message_type === 'assistant' &&
          !item.aviso &&
          dela.includes(atendido(item))
      );
  };
  const concluirAsDaTela = () =>
    esperando.filter(jaNaTela).forEach(pedido => {
      const resposta = jaNaTela(pedido);
      esperando = esperando.filter(outro => outro !== pedido);
      if (contados.has(atendido(resposta))) pedido.resolver(null);
      else concluir(pedido, resposta);
    });

  const naoSaiu = ({ mensagem }) => messages[posicaoDe(mensagem)].naoEnviada;
  // Já mandaram de novo o que a voz tinha guardado.
  const jaFoi = pedido =>
    pedido.falha ? posicaoDe(pedido.falha) < 0 : !naoSaiu(pedido);
  const aguardar = pedido => {
    if (pedido.resposta) return;
    pedido.espera = {
      texto: pedido.texto,
      mensagem: pedido.mensagem,
      juntoDe: pedido.falha ? undefined : store.pendente()?.id,
      conversando: () => false,
    };
    pedido.resposta = esperar(pedido.espera);
    pedido.resposta.catch(() => {});
  };

  // A conversa reaberta vem com outros balões, e continua sendo a mesma.
  const mesmaConversa = (primeira, conversa) =>
    !primeira ||
    posicaoDe(primeira) >= 0 ||
    Boolean(conversa && conversa === store.conversaAtual());
  // Os pedidos cuja fala ainda saía quando a conversa reabriu sem ela: o painel a devolve no fim do envio.
  let semBalao = [];
  const largar = pedido => {
    semBalao = semBalao.filter(outro => outro !== pedido);
    pedido.resolver(null);
  };
  // Reaberta, a pergunta dela está em outro balão, com o mesmo número: a voz continua esperando a resposta.
  const reencontrar = () => {
    const semLugarNaTela = ({ mensagem }) => posicaoDe(mensagem) < 0;
    const sumiram = esperando.filter(semLugarNaTela);
    esperando = esperando.filter(pedido => !semLugarNaTela(pedido));
    sumiram.forEach(pedido =>
      setTimeout(
        () => semBalao.includes(pedido) && largar(pedido),
        ESPERA_DO_BALAO_MS
      )
    );
    semBalao = [...semBalao, ...sumiram].filter(pedido => {
      const mesma = messages.find(({ idDoEnvio, pedidoDaPergunta }) =>
        [idDoEnvio, pedidoDaPergunta].includes(pedido.numero)
      );
      if (!mesma) return true;
      esperando.push(Object.assign(pedido, { mensagem: mesma.id }));
      return false;
    });
  };
  let conversaVista = store.conversaAtual();
  let vistas = new Set(messages.map(item => item.id));
  watch(
    () => [
      store.conversaAtual(),
      ...messages.map(
        item => `${item.id}:${item.pedidoJunto || ''}:${item.naoEnviada || ''}`
      ),
    ],
    () => {
      const novas = messages.filter(item => !vistas.has(item.id));
      const [primeira] = vistas;
      if (!mesmaConversa(primeira, conversaVista)) esquecerGuardados();
      else reencontrar();
      if (conversaVista !== store.conversaAtual()) semBalao.forEach(largar);
      conversaVista = store.conversaAtual();
      vistas = new Set(messages.map(item => item.id));
      // A conversa da tela mudou: ninguém mais vai responder ao que era da outra.
      esperando
        .filter(pedido => !vistas.has(pedido.mensagem))
        .forEach(pedido => pedido.resolver(null));
      esperando = esperando.filter(pedido => vistas.has(pedido.mensagem));
      deNovo = deNovo.filter(({ mensagem }) => vistas.has(mensagem));
      deNovo.filter(jaFoi).forEach(aguardar);
      const perdidos = esperando.filter(naoSaiu);
      esperando = esperando.filter(pedido => !naoSaiu(pedido));
      perdidos.forEach(pedido =>
        recusar(pedido, t('AUTONOMIA_GUIDE.NOT_SENT'), true)
      );
      novas
        .filter(item => item.message_type === 'assistant' && !item.aviso)
        .forEach(responder);
      concluirAsDaTela();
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
    const conversa = store.conversaAtual();
    return () => conta.value === daConta && mesmaConversa(primeira, conversa);
  };

  // Buscar uma resposta perdida troca o pedido que a tela acompanha: espera o que está em curso.
  const podeIr = antes =>
    podeEnviar() &&
    !(store.temPendente() && messages[posicaoDe(antes?.falha)]?.retomar);

  // -> `false` quando ela já está em outro lugar.
  const vezDeEnviar = (antes, aindaAqui) =>
    new Promise(pode => {
      if (!aindaAqui() || podeIr(antes)) {
        pode(aindaAqui());
        return;
      }
      const parar = watch([() => podeIr(antes), aindaAqui], ([sim, aqui]) => {
        if (!sim && aqui) return;
        parar();
        pode(aindaAqui());
      });
    });

  // -> `false` quando o painel não aceitou.
  const mandar = (texto, antes, lugar) => {
    if (!antes) return enviar(texto, { lugar });
    // A conversa foi reaberta, e o balão dele não está mais nela: vai em outro, com o mesmo número.
    if (posicaoDe(antes.mensagem) < 0)
      return enviar(texto, { lugar, repetida: { idDoEnvio: antes.idDoEnvio } });
    if (antes.falha) return tentarDeNovo(messages[posicaoDe(antes.falha)]);
    reenviar(messages[posicaoDe(antes.mensagem)]);
    return true;
  };

  const enviarJa = async (texto, andar, conversando, lugar, antes) => {
    deNovo = deNovo.filter(pedido => pedido !== antes);
    if (antes && posicaoDe(antes.mensagem) >= 0 && jaFoi(antes)) {
      aguardar(antes);
      // Ela segue na conversa: a voz conta esta resposta, e a tela dela abre, como se tivesse ido agora.
      Object.assign(antes.espera, { andar, conversando });
      return antes.resposta;
    }
    // A conversa reaberta já veio com ele: chegou da primeira vez, e a resposta está na tela ou ainda vem.
    const jaVeio =
      antes && messages.find(item => item.pedidoDaPergunta === antes.idDoEnvio);
    if (jaVeio && (jaNaTela({ mensagem: jaVeio.id }) || store.temPendente())) {
      const resposta = esperar({
        mensagem: jaVeio.id,
        texto,
        andar,
        conversando,
      });
      concluirAsDaTela();
      return resposta;
    }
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
  const perguntar = (texto, andar, conversando, lugar, antes) => {
    const aindaAqui = lugarDeAgora();
    return new Promise((resolver, naoDeu) => {
      vez = vez.then(async () => {
        if (await vezDeEnviar(antes, aindaAqui))
          enviarJa(texto, andar, conversando, lugar, antes).then(
            resolver,
            naoDeu
          );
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
