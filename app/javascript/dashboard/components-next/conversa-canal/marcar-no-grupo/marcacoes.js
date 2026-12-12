// Marcar uma pessoa do grupo com @ (#3329): a lista de pessoas e a busca das marcações no texto.
// O texto tem só o nome. Quem troca o nome pelo código do WhatsApp é o servidor (Waha::MarcacaoNoGrupo), com a mesma regra
// de acharMarcacoes: mudou aqui, muda lá.
// Na que CHEGA do WhatsApp (recebida ou mandada pelo celular da caixa) é o contrário: o texto tem o número, o servidor grava de quem ele é (Waha::MarcacaoRecebida), e
// `comNomes` põe o nome na hora de mostrar.
import MessageFormatter from 'shared/helpers/MessageFormatter';
import { semAcento } from 'dashboard/helper/semAcento';
import {
  soDigitosDoTelefone,
  telefoneLegivel,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

export const CLASSES_DA_MARCACAO = 'text-n-blue-11 font-medium';
const DIGITOS_DO_FINAL = 4;
// Sinais que o painel leria como formatação, link ou variável: no nome dentro da mensagem, viram espaço.
const SINAIS_DO_TEXTO = '*_~`[]<>{}|\\';
// Colados no fim do nome, quebram a marcação no WhatsApp.
const QUEBRA_A_MARCACAO = '_*~`';
// O que se digita num telefone, além dos números.
const SINAIS_DO_TELEFONE = '+-(). ';

const nomeNoTexto = nome =>
  [...(nome || '')]
    .map(letra => (SINAIS_DO_TEXTO.includes(letra) ? ' ' : letra))
    .join('')
    .split(' ')
    .filter(Boolean)
    .join(' ');

// Cada pessoa com o seu rótulo, porque é por ele que se sabe quem foi marcado. Dois iguais (mesmo nome, sem telefone ou com
// o mesmo final) ganham um número, sempre na mesma ordem: "@Ana" e "@Ana (2)".
const semRotuloRepetido = pessoas => {
  const usados = new Set();
  const unico = rotulo => {
    let livre = rotulo;
    for (let n = 2; usados.has(livre); n += 1) livre = `${rotulo} (${n})`;
    usados.add(livre);
    return livre;
  };
  return [...pessoas]
    .sort((a, b) => a.id.localeCompare(b.id))
    .map(pessoa => ({ ...pessoa, rotulo: unico(pessoa.rotulo) }));
};

const palavras = texto => semAcento(texto).split(' ').filter(Boolean);

// O nome que a conversa mostra, quando o guardado é outro (#3743). Fica de fora quando cada palavra dele é uma palavra
// do nome guardado ("Bia Souza" em "Bia Souza Loja"). "Ana" não está em "Mariana" nem em "Anabela".
const outroNome = (nome, noGrupo) => {
  const doPainel = palavras(nome);
  const jaEsta = palavras(noGrupo).every(palavra => doPainel.includes(palavra));
  return noGrupo && !jaEsta ? noGrupo : '';
};

// Com nome primeiro, em ordem alfabética; quem só tem telefone fica no fim. Nome repetido no grupo entra na mensagem com o
// fim do telefone: `repetido({ nome, final })`. Vale o nome que a conversa mostra, quando é outro (#3743): é ele que a
// pessoa vê no grupo e é ele que entra na mensagem. O do painel fica em `salvoComo`, e também acha a pessoa.
export const prepararPessoas = (lista, repetido) => {
  const vezes = new Map();
  const pessoas = lista.map(
    ({ id, name, phone_number: numero, nome_no_grupo: noGrupo }) => {
      const doPainel = name || '';
      const noGrupoOutro = outroNome(doPainel, noGrupo);
      const nome = noGrupoOutro || doPainel;
      const limpo = nomeNoTexto(nome);
      const chave = semAcento(limpo);
      vezes.set(chave, (vezes.get(chave) || 0) + 1);
      const telefone = telefoneLegivel(numero);
      const digitos = soDigitosDoTelefone(numero);
      return {
        id,
        nome,
        salvoComo: noGrupoOutro ? doPainel : '',
        // Mesmo quando não aparece, o nome da conversa acha a pessoa: "Maria Souza" em "Maria de Souza".
        noGrupo: noGrupo || '',
        telefone,
        digitos,
        limpo,
        chave,
      };
    }
  );
  const rotuladas = pessoas
    .map(({ limpo, chave, ...pessoa }) => {
      const final = pessoa.digitos.slice(-DIGITOS_DO_FINAL);
      const nome =
        limpo && final && vezes.get(chave) > 1
          ? repetido({ nome: limpo, final })
          : limpo || pessoa.telefone;
      return { ...pessoa, rotulo: `@${nome}` };
    })
    .filter(({ rotulo }) => rotulo.length > 1);
  return semRotuloRepetido(rotuladas).sort(
    (a, b) =>
      Number(!a.nome) - Number(!b.nome) ||
      a.nome.localeCompare(b.nome) ||
      a.telefone.localeCompare(b.telefone)
  );
};

// Primeiro o nome que começa com o que foi digitado, depois outra palavra do nome, depois o resto.
const posto = (nome, procurado) => {
  if (nome.startsWith(procurado)) return 0;
  return nome.split(' ').some(palavra => palavra.startsWith(procurado)) ? 1 : 2;
};

const ehNumero = letra => letra >= '0' && letra <= '9';

export const pareceTelefone = busca =>
  [...busca].every(
    letra => ehNumero(letra) || SINAIS_DO_TELEFONE.includes(letra)
  );

// "0000-0002" procura no telefone; "10", "10h" e "Carlos 2" só no nome.
const telefoneProcurado = busca => {
  const digitos = pareceTelefone(busca) ? soDigitosDoTelefone(busca) : '';
  return digitos.length >= DIGITOS_DO_FINAL ? digitos : '';
};

// Pelo nome que a conversa mostra e pelo do painel (#3743): vale o que estiver mais perto do que foi digitado.
export const filtrarPessoas = (pessoas, busca) => {
  const procurado = semAcento(busca.trim());
  if (!procurado) return pessoas;
  const digitos = telefoneProcurado(busca);
  return pessoas
    .map(pessoa => {
      const nomes = [pessoa.nome, pessoa.salvoComo, pessoa.noGrupo]
        .filter(Boolean)
        .map(semAcento)
        .filter(nome => nome.includes(procurado));
      return {
        pessoa,
        achou:
          nomes.length > 0 || (digitos && pessoa.digitos.includes(digitos)),
        lugar: Math.min(2, ...nomes.map(nome => posto(nome, procurado))),
      };
    })
    .filter(({ achou }) => achou)
    .sort((a, b) => a.lugar - b.lugar)
    .map(({ pessoa }) => pessoa);
};

const letraOuNumero = letra =>
  letra.toLowerCase() !== letra.toUpperCase() || ehNumero(letra);

// O ProseMirror mostra a quebra de linha como \0.
const comecoDePalavra = letra => !letra || letra === '\0' || !letra.trim();

const nomeAcaba = resto => {
  const letra = resto.startsWith('\\') ? resto[1] : resto[0];
  return !letra || !(QUEBRA_A_MARCACAO.includes(letra) || letraOuNumero(letra));
};

// Na que vai sair, só conta o que o WhatsApp vai reconhecer. Na que chegou de lá, já marcada, basta não estar colada em letra
// ou número: "(@Ana)" e "oi,@Ana" valem.
const REGRA_DO_PAINEL = { comeca: comecoDePalavra, acaba: nomeAcaba };
const solto = letra => !letra || !letraOuNumero(letra);
const REGRA_DO_WHATSAPP = { comeca: solto, acaba: resto => solto(resto[0]) };

// [início, fim] de cada marcação inteira no texto, a de nome mais longo primeiro.
export const acharMarcacoes = (
  texto,
  rotulos,
  { comeca, acaba } = REGRA_DO_PAINEL
) => {
  const doMaisLongo = [...rotulos].sort((a, b) => b.length - a.length);
  const achadas = [];
  let inicio = rotulos.length ? texto.indexOf('@') : -1;
  while (inicio >= 0) {
    const daqui = texto.slice(inicio);
    const rotulo = comeca(texto[inicio - 1])
      ? doMaisLongo.find(
          candidato =>
            daqui.startsWith(candidato) &&
            acaba(daqui.slice(candidato.length, candidato.length + 2))
        )
      : null;
    const fim = inicio + (rotulo || '@').length;
    if (rotulo) achadas.push([inicio, fim]);
    inicio = texto.indexOf('@', fim);
  }
  return achadas;
};

// O que vai em `content_attributes.whatsapp_mentions`: só quem continua inteiro no texto.
export const marcacoesDoTexto = (texto, escolhidas) => {
  const achados = new Set(
    acharMarcacoes(
      texto,
      escolhidas.map(({ rotulo }) => rotulo)
    ).map(([inicio, fim]) => texto.slice(inicio, fim))
  );
  return escolhidas
    .filter(({ rotulo }) => achados.has(rotulo))
    .map(({ id, rotulo }) => ({ id, text: rotulo }));
};

// O texto que chegou do WhatsApp com o nome no lugar do número de cada pessoa marcada. O `id` começa com o número que está no texto.
export const comNomes = (texto, marcacoes) => {
  const nomes = new Map(
    (Array.isArray(marcacoes) ? marcacoes : [])
      .filter(marcacao => marcacao?.id && marcacao.text)
      .map(({ id, text }) => [`@${id.split('@')[0]}`, text])
  );
  if (!nomes.size || typeof texto !== 'string') return texto;

  let depois = 0;
  const partes = acharMarcacoes(
    texto,
    [...nomes.keys()],
    REGRA_DO_WHATSAPP
  ).map(([inicio, fim]) => {
    const parte =
      texto.slice(depois, inicio) + nomes.get(texto.slice(inicio, fim));
    depois = fim;
    return parte;
  });
  return partes.join('') + texto.slice(depois);
};

const pintar = (no, inicio, fim) => {
  const alvo = no.splitText(inicio);
  alvo.splitText(fim - inicio);
  const nome = document.createElement('span');
  nome.className = CLASSES_DA_MARCACAO;
  // Telefone não quebra no meio; nome comprido pode quebrar.
  if (alvo.data.startsWith('@+')) nome.classList.add('whitespace-nowrap');
  nome.textContent = alvo.data;
  alvo.replaceWith(nome);
};

const corpo = html => new DOMParser().parseFromString(html, 'text/html').body;

// O balão troca a pontuação do texto ("D'Ávila" vira "D’Ávila"): o nome é procurado como foi escrito e como aparece.
const comoAparece = rotulo =>
  corpo(new MessageFormatter(rotulo).formattedMessage).textContent.trim();

// O nome que tem um endereço ("Ana - loja.com.br") não vira link: quem o escolheu foi a própria pessoa, e o azul o procura
// inteiro.
const semLinkNoNome = (balao, rotulos) =>
  balao.querySelectorAll('a').forEach(link => {
    const antes = link.previousSibling?.data || '';
    const doNome = rotulos.some(rotulo => {
      const posicao = rotulo.indexOf(link.textContent);
      return posicao > 0 && antes.endsWith(rotulo.slice(0, posicao));
    });
    if (!doNome) return;
    const pai = link.parentNode;
    link.replaceWith(link.textContent);
    pai.normalize();
  });

// O HTML do balão com os nomes marcados em azul. Só mexe em texto já pronto: o nome nunca vira HTML.
export const corNoBalao = (html, marcacoes, { doWhatsapp = false } = {}) => {
  const rotulos = Array.isArray(marcacoes)
    ? marcacoes
        .map(marcacao => marcacao?.text)
        .filter(texto => texto && typeof texto === 'string')
    : [];
  if (!rotulos.length) return html;

  const procurados = [...rotulos, ...rotulos.map(comoAparece)].filter(Boolean);
  const balao = corpo(html);
  semLinkNoNome(balao, procurados);
  const andar = document.createTreeWalker(balao, NodeFilter.SHOW_TEXT);
  const textos = [];
  while (andar.nextNode()) textos.push(andar.currentNode);
  textos.forEach(no =>
    acharMarcacoes(
      no.data,
      procurados,
      doWhatsapp ? REGRA_DO_WHATSAPP : REGRA_DO_PAINEL
    )
      .reverse()
      .forEach(([inicio, fim]) => pintar(no, inicio, fim))
  );
  return balao.innerHTML;
};
