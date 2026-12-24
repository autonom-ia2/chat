import { computed, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';

// #4093: a volta do login do Instagram (Instagram::VoltaDaReautorizacao). `conexao` ('ok', 'nao_deu' ou '') sai do endereço
// assim que é lida: recarregar a tela não repete o aviso, e o link copiado dela não o leva junto. `liberou`: o link que a
// nossa equipe manda depois de liberar (?liberou=1).
// alvo: () => o que está na tela (a conversa, o perfil, o anúncio). A volta é só dele: trocou, o aviso não vai junto.
const VOLTAS = ['ok', 'nao_deu'];

export const useVoltaDoInstagram = alvo => {
  const route = useRoute();
  const router = useRouter();
  const conexao = ref('');

  watch(alvo, () => {
    conexao.value = '';
  });
  watch(
    () => route.query.conexao,
    valor => {
      if (!VOLTAS.includes(valor)) return;
      conexao.value = valor;
      const { conexao: _conexao, ...query } = route.query;
      router.replace({ query });
    },
    { immediate: true }
  );

  const liberou = computed(() => route.query.liberou === '1');
  return { conexao, liberou };
};
