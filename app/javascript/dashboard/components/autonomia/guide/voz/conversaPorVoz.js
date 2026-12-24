// O que acontece numa conversa por voz com o Guia (#4086), sem áudio nem rede: os eventos do GPT-Live entram, o estado
// da barra sai, e cada pedido da pessoa vai para o mesmo Guia do texto (`perguntar`).
//
// A voz não sabe fazer nada na conta. Quando a pessoa pede algo, o GPT-Live avisa ("delegação") sem dizer o quê: o
// pedido é o que ela falou desde o último, e por isso a transcrição é guardada aqui.
import { criarFalaPorFrase, paraFalar } from './falaPorFrase';

export const FASES = {
  CONECTANDO: 'conectando',
  OUVINDO: 'ouvindo',
  FALANDO: 'falando',
  FAZENDO: 'fazendo',
};

// O GPT-Live recusa resultado acima de 500 tokens de uma vez. Em português, 900 caracteres ficam bem abaixo disso.
export const MAX_POR_VEZ = 900;
// Trabalho longo: calado por mais tempo que isto, ele avisa que continua (na prova, o maior silêncio foi de 4,2 s).
export const SILENCIO_NO_TRABALHO_MS = 3500;
// Com um passo novo para contar, não precisa esperar tanto.
export const SILENCIO_COM_PASSO_MS = 2000;

const LEMBRETE =
  'O trabalho ainda está rodando. Diga em poucas palavras, diferentes das anteriores, que você continua nisso. Não invente resultado.';
const CORRECAO = 'Correção do que você já contou: ';
// Lista grande lida item por item cansa: ela já vê tudo na tela.
const RESTO_LONGO = 200;
const CONTINUACAO =
  'O resto da resposta, que a pessoa já vê na tela. Não leia item por item: conte só o principal em uma frase e, se terminar em pergunta, faça a pergunta. ';
const SEM_RESPOSTA =
  'Não deu para concluir agora. Diga isso em uma frase e convide a pessoa a pedir de novo. Não invente o motivo.';

// Corta no espaço mais próximo do limite, para nenhuma palavra sair partida na voz.
export const emPedacos = texto => {
  const pedacos = [];
  let resto = (texto || '').trim();
  while (resto.length > MAX_POR_VEZ) {
    const espaco = resto.lastIndexOf(' ', MAX_POR_VEZ);
    const corte = espaco > 0 ? espaco : MAX_POR_VEZ;
    pedacos.push(resto.slice(0, corte));
    resto = resto.slice(corte).trim();
  }
  if (resto) pedacos.push(resto);
  return pedacos;
};

export const criarConversaPorVoz = ({
  enviar,
  perguntar,
  aoMudar = () => {},
  agora = () => Date.now(),
}) => {
  // `quem` disse a `frase`: 'pessoa' ou 'guia'.
  const estado = { fase: FASES.CONECTANDO, quem: null, frase: '' };
  let ultimaFala = null;
  let faladoSemPedido = '';
  let trabalhos = 0;
  let falando = false;
  let ultimaVoz = agora();
  let encerrada = false;
  // O que o Guia está fazendo agora, na frase que a tela mostra, e se a voz já contou.
  let passo = '';
  let passoNovo = false;
  let fraseVista = '';
  let ultimaDelegacao = null;
  const delegacoes = new Set();
  let ultimaAtividade = agora();

  const mudar = mudanca => {
    Object.assign(estado, mudanca);
    aoMudar({ ...estado });
  };

  const faseAtual = () => {
    if (falando) return FASES.FALANDO;
    return trabalhos > 0 ? FASES.FAZENDO : FASES.OUVINDO;
  };

  const instruir = texto =>
    enviar({
      type: 'session.instructions.append',
      delegation_id: null,
      content: texto,
    });

  const juntar = (quem, pedaco) => {
    ultimaAtividade = agora();
    if (ultimaFala?.quem === quem) ultimaFala.texto += pedaco;
    else ultimaFala = { quem, texto: pedaco };
    return ultimaFala.texto.trim();
  };

  const responder = (id, texto) =>
    emPedacos(texto).forEach(content =>
      enviar({ type: 'session.commentary.append', delegation_id: id, content })
    );

  // O andamento de um pedido: `frase` é o passo que começou, `texto` é a resposta escrita até aqui.
  const acompanhar =
    (id, fala) =>
    ({ frase, texto }) => {
      if (encerrada) return;
      // A frase continua na tela enquanto o texto chega: só a que mudou é passo novo.
      if (frase && frase !== fraseVista) {
        fraseVista = frase;
        passo = frase;
        passoNovo = true;
      }
      // Ela já pediu outra coisa enquanto ouvia esta: o resto fica na tela.
      if (fala.comecou() && id !== ultimaDelegacao) return;
      const frases = fala.andar(texto);
      if (!frases.length) return;
      ultimaVoz = agora();
      passo = '';
      passoNovo = false;
      frases.forEach(dita => responder(id, dita));
    };

  const concluir = (id, fala, texto) => {
    const { resto, correcao } = fala.terminar(texto);
    if (correcao) responder(id, `${CORRECAO}${correcao}`);
    else if (!fala.comecou()) responder(id, resto);
    else if (id === ultimaDelegacao)
      responder(id, resto.length > RESTO_LONGO ? CONTINUACAO + resto : resto);
  };

  const trabalhar = async id => {
    // A mesma delegação pode chegar de novo: o pedido dela roda uma vez só.
    if (delegacoes.has(id)) return;
    delegacoes.add(id);
    ultimaDelegacao = id;
    fraseVista = '';
    const fala = criarFalaPorFrase();
    const pedido = faladoSemPedido.trim();
    faladoSemPedido = '';
    trabalhos += 1;
    ultimaVoz = agora();
    mudar({ fase: faseAtual() });
    try {
      const texto = pedido
        ? await perguntar(pedido, acompanhar(id, fala))
        : null;
      if (encerrada) return;
      // `null`: a mensagem entrou no trabalho em curso, que responde pelas duas.
      if (texto) concluir(id, fala, texto);
    } catch {
      if (!encerrada) responder(id, SEM_RESPOSTA);
    } finally {
      trabalhos -= 1;
      if (!encerrada) mudar({ fase: faseAtual() });
    }
  };

  const tratar = {
    'session.started': () => mudar({ fase: faseAtual() }),
    'session.input_transcript.delta': ({ delta }) => {
      faladoSemPedido += delta;
      mudar({ quem: 'pessoa', frase: juntar('pessoa', delta) });
    },
    'session.output_transcript.delta': ({ delta }) => {
      ultimaVoz = agora();
      mudar({ quem: 'guia', frase: juntar('guia', delta) });
    },
    'session.delegation.created': ({ delegation }) => trabalhar(delegation.id),
  };

  return {
    estado,
    receber: evento => (encerrada ? undefined : tratar[evento.type]?.(evento)),
    // Quem sabe se ele está falando é o som que chega, não a transcrição: ela vem antes da voz.
    somDoGuia: tocando => {
      if (tocando) ultimaVoz = agora();
      if (tocando === falando || encerrada) return;
      falando = tocando;
      mudar({ fase: faseAtual() });
    },
    // Chamado de tempos em tempos por quem toca o áudio.
    lembrar: () => {
      if (encerrada || !trabalhos) return;
      const espera = passoNovo
        ? SILENCIO_COM_PASSO_MS
        : SILENCIO_NO_TRABALHO_MS;
      if (agora() - ultimaVoz < espera) return;
      ultimaVoz = agora();
      passoNovo = false;
      instruir(
        passo ? `${LEMBRETE} O que está acontecendo: ${passo}` : LEMBRETE
      );
    },
    // O que ela escreveu na barra também é pedido, e a voz conta o resultado.
    escrever: async (pedido, lugar, antes) => {
      trabalhos += 1;
      ultimaVoz = agora();
      juntar('pessoa', pedido);
      mudar({ quem: 'pessoa', frase: pedido, fase: faseAtual() });
      try {
        const texto = await perguntar(pedido, undefined, lugar, antes);
        if (encerrada || !texto) return;
        instruir(
          `A pessoa escreveu um pedido e ele já foi atendido. Conte em uma ou duas frases: ${emPedacos(paraFalar(texto))[0]}`
        );
      } catch {
        if (!encerrada) instruir(SEM_RESPOSTA);
      } finally {
        trabalhos -= 1;
        if (!encerrada) mudar({ fase: faseAtual() });
      }
    },
    // Há quanto tempo ninguém fala. Trabalhando ou falando, não conta.
    paradaHa: () => {
      if (falando || trabalhos) ultimaAtividade = agora();
      return agora() - ultimaAtividade;
    },
    // Algo que aconteceu na tela, para a voz contar ou saber.
    contar: texto => {
      if (encerrada) return;
      ultimaAtividade = agora();
      emPedacos(texto).forEach(instruir);
    },
    encerrar: () => {
      encerrada = true;
    },
  };
};
