import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';

const T = 'RELACIONAMENTOS_OPORTUNIDADES.ACOES';
const NINGUEM_RECEBE = 'ninguem_recebe';
const STATUS_RECUSADO = 422;
// O aviso tem mais de uma linha: o tempo padrão (2,5 s) não dá para ler.
const COM_CALMA = { duration: 8000 };

const recusouPorNinguem = falha =>
  falha?.response?.status === STATUS_RECUSADO &&
  falha.response.data?.error === NINGUEM_RECEBE;

// #4144 — "Criar campanha" e "Criar cards" do herói da oportunidade valem para
// o grupo inteiro que está na tela (com a busca e os filtros), sem marcar
// ninguém:
//  - campanha: as pessoas viram um Público e a campanha nova abre com ele já
//    escolhido. Quem não pode receber fica de fora, e a tela diz quantas foram.
//    Se ninguém pode, `ninguemRecebe` liga e o herói troca o botão pelo próximo
//    passo, até a lista mudar (outro grupo, outra busca, o telefone de alguém
//    corrigido pelo lápis);
//  - cards: abre o diálogo de sempre (DialogoCriarCards) com todo mundo.
// `fazendo` diz qual dos dois botões está esperando. Um por vez; se a pessoa
// trocar de grupo ou sair da tela durante a espera, a resposta é descartada.
export const ACOES_DA_OPORTUNIDADE = { CAMPANHA: 'campanha', CARDS: 'cards' };

export const useAcoesDaOportunidade = ({
  lista,
  acoes,
  nome,
  aoAbrirCards,
}) => {
  const { t } = useI18n();
  const route = useRoute();
  const router = useRouter();
  const fazendo = ref('');
  const ninguemRecebe = ref(false);
  const consulta = () => [
    lista.grupo.value,
    lista.busca.value,
    lista.filtros.value,
    route.name,
    route.query,
  ];
  watch([consulta, lista.itens], () => {
    ninguemRecebe.value = false;
  });

  const umPorVez = async (qual, fazer, aoFalhar) => {
    if (fazendo.value) return;
    fazendo.value = qual;
    const antes = consulta();
    const mudou = () =>
      consulta().some((valor, indice) => valor !== antes[indice]);
    try {
      const pessoas = await lista.todosDoGrupo();
      if (!mudou()) await fazer(pessoas, mudou);
    } catch (falha) {
      if (!mudou()) aoFalhar(falha);
    } finally {
      fazendo.value = '';
    }
  };
  const erroGenerico = () => useAlert(t('RELACIONAMENTOS.COMUM.ERRO_GENERICO'));

  const criarCampanha = () =>
    umPorVez(
      ACOES_DA_OPORTUNIDADE.CAMPANHA,
      async (pessoas, mudou) => {
        const { publicoId, deFora } = await acoes.criarPublico({
          pessoas,
          nome: nome(),
        });
        if (mudou()) return;
        if (deFora) {
          useAlert(
            t(`${T}.FICARAM_DE_FORA`, { count: deFora }, deFora),
            COM_CALMA
          );
        }
        router.push({
          name: 'campaigns_journey_new',
          query: { audience: publicoId },
        });
      },
      falha => {
        if (recusouPorNinguem(falha)) {
          ninguemRecebe.value = true;
          return;
        }
        useAlert(t(`${T}.ERRO_CAMPANHA`), COM_CALMA);
      }
    );

  const criarCards = () =>
    umPorVez(
      ACOES_DA_OPORTUNIDADE.CARDS,
      async pessoas => aoAbrirCards(pessoas),
      erroGenerico
    );

  return { fazendo, ninguemRecebe, criarCampanha, criarCards };
};
