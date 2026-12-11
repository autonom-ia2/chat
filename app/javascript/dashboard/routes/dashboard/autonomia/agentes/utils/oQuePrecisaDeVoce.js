import { precisaDeVoce } from './estadoDoMaterial';
import { problemaDaFonte } from './motivoDaFonte';
import { continuadosNaLista, siteLido, sitesQueCairamDeNovo } from './siteLido';

// #3672 — "o que precisa de você" no material, numa fila só: a página conta o tamanho dela ("N coisas no material
// precisam de você") e a gaveta a percorre um cartão por vez ("Precisa de você · 1 de N"). Antes, a página somava os
// materiais que só a linha mostrava e a gaveta não, e os dois números não batiam.
// Cada item é uma coisa que a pessoa faz, com um passo na tela, e conta uma vez:
//   site_caiu        a página do site que não abriu nem na nova tentativa (utils/siteLido.js). Enquanto a nova
//                    tentativa está marcada ou rodando, o sistema resolve: não conta;
//   o que o servidor manda (Material::Problemas). O `paginas_de_fora` de um site lido inteiro leva o site e sai quando a
//                    continuação ("Ler as que faltaram") já existe ou acabou de ser pedida (`continuados`);
//   material         o material que precisa da pessoa e não tem cartão próprio (não deu para ler, a revisão não
//                    aprovou): o cartão traz o motivo e o passo da linha. Com a nova leitura marcada
//                    (`nova_leitura_em` no futuro, a mesma regra da linha em utils/motivoDaFonte.js) o sistema ainda
//                    está tentando: não conta.
// #3675 — o material que a pessoa acabou de pedir para ler de novo (`relendo`, pelo cartão ou pela linha) também sai:
// a leitura é o sistema trabalhando. Se ela falhar, ele volta.
// Só na Fase 2, que mostra o estado real de cada material: sem ela, a página não conta e a gaveta não mostra a fila.
// As páginas do site sem o que ler (`nao_lidas`, #3665) nunca contam: a linha só diz quantas são.
export const oQuePrecisaDeVoce = ({
  fontes = [],
  problemas = [],
  agora = Date.now(),
  continuados = [],
  relendo = [],
  fase2 = true,
} = {}) => {
  if (!fase2) return [];
  const lista = fontes || [];
  const fontePorId = id => lista.find(fonte => fonte.id === id) || null;
  // #3540 — também o arquivo cujo resto já veio em outro (`metadata.continua_de`, "Mandar o resto em outro arquivo").
  const arquivosContinuados = lista.flatMap(fonte =>
    fonte.metadata?.continua_de ? [fonte.metadata.continua_de] : []
  );
  const jaContinuados = new Set([
    ...continuadosNaLista(lista),
    ...arquivosContinuados,
    ...continuados,
  ]);
  const doServidor = (problemas || []).flatMap(problema => {
    const fonte =
      problema.tipo === 'paginas_de_fora' && fontePorId(problema.fontes?.[0]);
    if (fonte && jaContinuados.has(fonte.id)) return [];
    const lido = fonte && siteLido(fonte);
    if (!lido) return [problema];
    return [{ ...problema, site: lido }];
  });
  // O site que não abriu nem na nova tentativa vem antes: é ele que deixa o agente sem uma parte do site.
  const lendo = new Set(relendo);
  const cartoes = [
    ...sitesQueCairamDeNovo(lista, agora).filter(
      cartao => !cartao.fontes.some(id => lendo.has(id))
    ),
    ...doServidor,
  ];
  const comCartao = new Set(cartoes.flatMap(problema => problema.fontes || []));
  const materiais = lista
    .filter(
      fonte =>
        !comCartao.has(fonte.id) &&
        !lendo.has(fonte.id) &&
        precisaDeVoce(fonte) &&
        !problemaDaFonte(fonte, { agora: new Date(agora) })?.agendado
    )
    .map(fonte => ({
      id: `material-${fonte.id}`,
      tipo: 'material',
      fontes: [fonte.id],
      fonte,
    }));
  return [...cartoes, ...materiais];
};
