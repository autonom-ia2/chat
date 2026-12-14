import { computed } from 'vue';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';

// #3703 PR 4 — os alertas da conexão pronta. Corretora de verdade quase sempre tem alguma seguradora recusando o
// acesso: a conexão continua pronta, a tela nova mostra o alerta e o que fazer, e o agente segue cotando com as outras.
//   - seguradora que não aceita o acesso da corretora, vista numa cotação (`insurers_pending_auth`) ou na leitura dos
//     produtos (`integration_status: auth_required`);
//   - produto sem seguradora cotando;
//   - nenhum produto liberado (ou a lista nunca lida).
// Com o agente lido, só importa o que ele cota; sem ele, tudo o que a corretora tem.

const recusou = seg =>
  (seg?.integration_status ?? seg?.integrationStatus) === 'auth_required';

export function useAlertasDaConexao() {
  const { conexao, produtos, produtosDoAgente, agenteCota, situacaoDoAgente } =
    useConexaoDaCotacao();

  const temAgente = computed(() =>
    ['cotando', 'sem_canal', 'pausado', 'sem_produto'].includes(
      situacaoDoAgente.value
    )
  );
  const importa = produto => !temAgente.value || agenteCota(produto);

  // As seguradoras que recusaram numa cotação: { código => nome } (nome vazio em registro antigo, sem `by_code`).
  const daCotacao = computed(() => {
    const p = conexao.value.insurers_pending_auth;
    const porCodigo =
      p?.by_code && typeof p.by_code === 'object' ? p.by_code : null;
    return new Map(
      (Array.isArray(p?.codes) ? p.codes : []).map(codigo => [
        String(codigo),
        porCodigo?.[codigo] || '',
      ])
    );
  });

  // Por produto: quem recusou (pelo código, para juntar com a cotação, e pelo nome, que diz em qual cadastro a
  // corretora entra) e quantas cotam de fato. A recusa vista numa cotação vale para a seguradora em todo produto
  // (o acesso é da seguradora), mesmo com a leitura dos produtos ainda dizendo que ela está liberada.
  const porProduto = computed(() => {
    const mapa = new Map();
    (conexao.value.capabilities?.products ?? []).forEach(item => {
      const seguradoras = Array.isArray(item?.insurers) ? item.insurers : [];
      const codigo = seg => String(seg?.code || seg?.name || '');
      const recusada = seg =>
        recusou(seg) || (codigo(seg) && daCotacao.value.has(codigo(seg)));
      mapa.set(String(item?.product ?? ''), {
        recusadas: seguradoras
          .filter(seg => codigo(seg) && recusada(seg))
          .map(seg => ({
            codigo: codigo(seg),
            nome: seg?.name || seg?.code || '',
          })),
        cotam: seguradoras.filter(
          seg => seg?.enabled === true && !recusada(seg)
        ).length,
      });
    });
    return mapa;
  });
  const recusadasDo = produto =>
    porProduto.value.get(produto.product)?.recusadas ?? [];
  const cotamDe = produto =>
    porProduto.value.get(produto.product)?.cotam ?? produto.cotam;

  // Quem recusou, juntando a cotação e a leitura dos produtos, POR CÓDIGO: a mesma seguradora pode vir com nomes um
  // pouco diferentes das duas fontes. Registro antigo da cotação não tem `by_code`, e os nomes dele não dizem de que
  // código são: só valem quando nenhum código da cotação ganhou nome pela leitura (aí o conjunto é o mesmo, só a ordem
  // não se sabe). Se a leitura nomeou parte deles, os nomes antigos não dizem quem falta, e a tela mostra a contagem.
  const recusadas = computed(() => {
    const mapa = new Map(daCotacao.value);
    produtos.value.filter(importa).forEach(produto =>
      recusadasDo(produto).forEach(({ codigo, nome }) => {
        if (!mapa.get(codigo)) mapa.set(codigo, nome);
      })
    );
    const nomes = [...mapa.values()].filter(Boolean);
    const p = conexao.value.insurers_pending_auth;
    const codigosDaCotacao = [...daCotacao.value.keys()];
    const nenhumNomeado = codigosDaCotacao.every(codigo => !mapa.get(codigo));
    if (!p?.by_code && nenhumNomeado && Array.isArray(p?.names)) {
      p.names
        .filter(nome => nome && !nomes.includes(nome))
        .slice(0, codigosDaCotacao.length)
        .forEach(nome => nomes.push(nome));
    }
    const n = mapa.size;
    return n
      ? { n, nomes, em: daCotacao.value.size ? p.observed_at : null }
      : null;
  });

  const semSeguradora = produto => cotamDe(produto) === 0;
  // O que o produto diz, quando importa ao agente: nenhuma seguradora cotando, ou alguma recusando o acesso.
  const alertaDo = produto => {
    if (!importa(produto)) return null;
    if (semSeguradora(produto)) return 'sem_seguradora';
    return recusadasDo(produto).length ? 'recusa' : null;
  };
  const comAlerta = computed(
    () => Boolean(recusadas.value) || produtos.value.some(p => alertaDo(p))
  );

  const semProduto = computed(() => produtos.value.length === 0);
  // Sem produto porque a lista nunca foi lida (o healthcheck lê depois): a tela não afirma que nada está liberado.
  const produtosLidos = computed(() =>
    Boolean(conexao.value.last_capability_scan_at)
  );

  // Produtos do agente com alguma seguradora cotando. Se todas recusam em todos, o topo não diz que ele cota.
  const listaQueCota = computed(() =>
    produtosDoAgente.value.filter(p => cotamDe(p) > 0)
  );
  const produtosQueCotam = computed(() => listaQueCota.value.length);
  // Alguma seguradora cota algum produto que importa (com ou sem agente): sem isso, não há "outras" para seguir.
  const algumaCota = computed(() =>
    produtos.value.some(p => importa(p) && cotamDe(p) > 0)
  );
  const cotaDeFato = computed(
    () => situacaoDoAgente.value === 'cotando' && produtosQueCotam.value > 0
  );
  // A recusa é o passo do topo, salvo quando ele já tem um passo mais urgente (sem produto, ou o agente sem canal,
  // pausado ou por criar): aí ela fica no corpo.
  const recusaNoTopo = computed(
    () =>
      Boolean(recusadas.value) &&
      !semProduto.value &&
      !['sem_agente', 'sem_canal', 'pausado'].includes(situacaoDoAgente.value)
  );

  return {
    temAgente,
    importa,
    recusadas,
    recusadasDo,
    cotamDe,
    semSeguradora,
    alertaDo,
    comAlerta,
    semProduto,
    produtosLidos,
    listaQueCota,
    produtosQueCotam,
    algumaCota,
    cotaDeFato,
    recusaNoTopo,
  };
}
