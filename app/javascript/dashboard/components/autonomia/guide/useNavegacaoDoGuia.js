import { onBeforeUnmount } from 'vue';
import {
  NavigationFailureType,
  isNavigationFailure,
  useRouter,
} from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useLevarAteLa } from 'dashboard/composables/useLevarAteLa';
import { usePassosDoGuia } from 'dashboard/composables/usePassosDoGuia';

export const chaveDaTela = nav =>
  `${nav.route_name}:${JSON.stringify([nav.params || {}, nav.query || {}])}`;

// Para onde os botões da resposta levam: telas da conta e artigos (#4084).
export function useNavegacaoDoGuia({ semTelas, cobreATela, closePanel }) {
  const router = useRouter();
  const accountId = useMapGetter('getCurrentAccountId');
  const { destino, acender } = useLevarAteLa();
  const { guardar: guardarPassos, chegou } = usePassosDoGuia();

  // Resolve a backend `navigation` to a real router location, or null. Defense-in-depth: the route must
  // be in the guide allow-list AND resolve cleanly (router.resolve THROWS on a missing required param,
  // so a screen of ONE record without its id renders NO button instead of a dead one). The ids come
  // from the model, which read the account (#590). The route guards still enforce the user's
  // permission on push.
  const navLocation = nav => destino(nav?.route_name, nav?.params, nav?.query);

  // #636 — até 5 telas por resposta, na ordem em que o Guia escolheu. O store já normaliza
  // `navigations` (lista nova ou singular antigo, embrulhado) — aqui só falta filtrar pelas que o
  // roteador resolve de verdade (mesma defesa de `navLocation`, item a item).
  //
  // Calculado UMA VEZ por mensagem (revisão #637 do PR), não a cada leitura do template: o `v-for`
  // do template chama isto várias vezes por render (no `v-if` do bloco, de novo em cada botão, nos
  // dois layouts), e recalcular `router.resolve` a cada chamada é trabalho repetido à toa. A chave é
  // o próprio objeto do registro — imutável depois de criado — e ele nunca muda de conta no meio da
  // vida (troca de conta reseta o thread inteiro, `watch(accountId, () => store.reset())`).
  const telasValidasCache = new WeakMap();
  const telasValidas = item => {
    if (telasValidasCache.has(item)) return telasValidasCache.get(item);

    // #4083 — o botão que o servidor escreve (`botao`) leva a pessoa a conferir algo: aparece até onde não há telas.
    const valor = (item.navigations || [])
      .filter(nav => nav.botao || !semTelas())
      .map(nav => ({ nav, alvo: navLocation(nav) }))
      .filter(entrada => entrada.alvo);
    telasValidasCache.set(item, valor);
    return valor;
  };

  // Duas aparências (#636). Com no máximo uma tela e um artigo, o painel fica como sempre foi: um
  // botão de cada, rótulo fixo. Com mais de um item em qualquer lista, vira duas seções — "Ir
  // para" (botões) e "Para ler com calma" (links) — uma entrada por item, com o nome dela.
  const layoutMultiplo = item =>
    telasValidas(item).length > 1 || (item.artigos || []).length > 1;

  // No celular o Guia ocupa a tela: qualquer caminho que sai dele (tela, artigo,
  // conversa) tira o painel da frente, mesmo que a pessoa já esteja no lugar. O
  // `?guia=` é o contrário: é o link que abre o Guia.
  const pararDeOuvir = router.afterEach((para, de, falha) => {
    if (!cobreATela() || para.query?.guia || de.query?.guia) return;
    const jaEstavaLa = isNavigationFailure(
      falha,
      NavigationFailureType.duplicated
    );
    if (!falha || jaEstavaLa) closePanel();
  });
  onBeforeUnmount(pararDeOuvir);

  // Esta função não age sobre nada: só move a pessoa até a tela e (V2) destaca o
  // elemento de lá. Quem executa ação é `confirmarAcao`
  // (useAcaoDoGuia). No computador o painel fica ao lado, com o passo a passo; no
  // celular ele sai da frente e deixa os passos no pé da tela (GuiaPassos).
  const navigateTo = async (nav, item) => {
    const target = navLocation(nav);
    if (!target) return;
    if (cobreATela() && item?.message?.content) {
      guardarPassos({
        mensagem: item.id,
        texto: item.message.content,
        graficos: item.graficos,
        destaque: nav.highlight,
        enderecos: telasValidas(item).map(
          ({ alvo }) => router.resolve(alvo).path
        ),
        aConferir: telasValidas(item)
          .filter(entrada => entrada.nav.botao)
          .map(entrada => ({
            chave: chaveDaTela(entrada.nav),
            rotulo: entrada.nav.botao,
            alvo: entrada.alvo,
            card:
              entrada.nav.query?.card_id && String(entrada.nav.query.card_id),
          })),
        vendo: chaveDaTela(nav),
      });
    }
    const indo = router.push(target);
    acender(nav.highlight);
    await indo;
    chegou(router.currentRoute.value.path);
  };

  // O botão "ler o artigo completo" (#617) não passa pela guarda de rota da
  // tela (`destino`/`isGuideRoute`): ele não é uma tela DA CONTA que a permissão
  // de alguém restrinja, é o mesmo artigo que a ferramenta já leu com a
  // permissão de quem perguntou. Abre sempre que o Guia leu um.
  const abrirArtigo = artigo => {
    router.push({
      name: 'central_de_ajuda_artigo',
      params: { accountId: accountId.value, ref: artigo.ref },
    });
  };

  return {
    telasValidas,
    layoutMultiplo,
    chaveDaTela,
    navigateTo,
    abrirArtigo,
  };
}
