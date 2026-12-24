import { computed, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { GRUPO_PADRAO, ABAS } from '../fonte/grupos';
import { oportunidadeDe } from '../fonte/gruposDeOportunidade';
import { VISOES } from '../fonte/gruposDeCompra';
import { FILTROS_VAZIOS } from './filtros';

// #4144 — a oportunidade que o endereço pede (`?grupo=<id>`): a lista abre nela
// e o endereço a esquece quando a pessoa escolhe outro grupo. Fora da conta de
// seguros, ou com um id que a tela não conhece, não há oportunidade.
export const oportunidadeDoEndereco = (query, temSeguros) =>
  temSeguros ? oportunidadeDe(query.grupo) : null;

export const useOportunidadeNaLista = ({
  lista,
  visao,
  trocarVisao,
  temSeguros,
  naLista,
  naAbaDeSeguros,
  aoMudar,
}) => {
  const route = useRoute();
  const router = useRouter();
  const pedida = computed(() =>
    naLista.value ? oportunidadeDoEndereco(route.query, temSeguros.value) : null
  );
  // A que está na tela: o herói, a pílula e os botões são dela.
  const oportunidade = computed(() =>
    temSeguros.value && visao.value === VISOES.CONVERSA
      ? oportunidadeDe(lista.grupo.value)
      : null
  );

  // O endereço mudou com a lista aberta (o cartão da aba Seguros, o "voltar" do
  // navegador): a lista vai para a oportunidade, ou sai dela. Quem vem da aba
  // Seguros só troca o grupo: a página relê a lista inteira logo depois. A
  // oportunidade abre sem a busca e os filtros que ficaram em Pessoas: a lista
  // tem a mesma quantidade de gente que o cartão disse.
  watch([pedida, naAbaDeSeguros], ([nova], [, vinhaDosSeguros]) => {
    if (!naLista.value) return;
    if (nova && visao.value !== VISOES.CONVERSA) trocarVisao(VISOES.CONVERSA);
    const destino = nova?.id ?? GRUPO_PADRAO[ABAS.PESSOAS];
    if (!nova && !oportunidadeDe(lista.grupo.value)) return;
    if (vinhaDosSeguros) {
      aoMudar();
      lista.grupo.value = destino;
      if (nova) {
        lista.busca.value = '';
        lista.filtros.value = { ...FILTROS_VAZIOS };
      }
      return;
    }
    lista.escolherGrupo(destino);
  });
  watch(lista.grupo, atual => {
    if (!pedida.value || pedida.value.id === atual) return;
    router.replace({
      query: Object.fromEntries(
        Object.entries(route.query).filter(([chave]) => chave !== 'grupo')
      ),
    });
  });

  return { oportunidade };
};
