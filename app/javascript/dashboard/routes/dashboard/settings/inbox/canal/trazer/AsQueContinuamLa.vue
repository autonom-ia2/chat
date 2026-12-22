<script setup>
// #4012 — o Instagram recusou as novas, e as de antes continuam lá: a pessoa vê isso e pode tirar. O toque lê o que está no
// ar na hora e mostra quais saem. As recusadas e as versões mais curtas ficam na tela, para ela continuar.
import { nextTick, ref } from 'vue';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import ConfirmarTirar from './ConfirmarTirar.vue';
import { FALHA_DE_TIRAR } from './telaDasPerguntas';

const props = defineProps({
  // As que a última leitura encontrou no Instagram.
  perguntas: { type: Array, required: true },
  // () => as que estão lá agora, ou null quando não deu para ver.
  conferir: { type: Function, required: true },
  // () => 'saiu' | 'continuam' | 'nao_sabemos' | 'entrar'
  tirar: { type: Function, required: true },
});

const raiz = ref(null);
const janela = ref(null);
// 'ver' | 'tirar': o que espera a resposta.
const esperando = ref('');
const falha = ref('');
const saiu = ref(false);

// O botão tocado some: o foco segue para o aviso que ficou no lugar.
const focarOAviso = async () => {
  await nextTick();
  raiz.value
    ?.querySelector('[data-aviso-titulo]')
    ?.focus({ preventScroll: true });
};
const verAgora = async () => {
  esperando.value = 'ver';
  const la = await props.conferir();
  esperando.value = '';
  falha.value = la ? '' : 'AINDA_LA.NAO_VIU';
  if (la?.length) {
    janela.value?.open();
    return;
  }
  saiu.value = Boolean(la);
  focarOAviso();
};
const tirarAgora = async () => {
  esperando.value = 'tirar';
  const resultado = await props.tirar();
  esperando.value = '';
  janela.value?.close();
  falha.value = FALHA_DE_TIRAR[resultado];
  saiu.value = resultado === 'saiu';
  focarOAviso();
};
const tentarDeNovo = () =>
  falha.value === 'AINDA_LA.NAO_VIU' ? verAgora() : tirarAgora();
</script>

<template>
  <div ref="raiz" class="contents" data-as-que-continuam>
    <AvisoDaJornada
      v-if="falha"
      icone="i-lucide-circle-alert"
      alerta
      :data-falha="falha"
      :titulo="$t(`INSTAGRAM_PORTAS.PERGUNTAS.${falha}.TITULO`)"
      :texto="$t(`INSTAGRAM_PORTAS.PERGUNTAS.${falha}.TEXTO`)"
    >
      <template #acoes>
        <BotaoDaJornada
          secundario
          icone="i-lucide-refresh-cw"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR')"
          :carregando="Boolean(esperando)"
          data-tentar-de-novo
          @click="tentarDeNovo"
        />
      </template>
    </AvisoDaJornada>
    <AvisoDaJornada
      v-else-if="saiu"
      tom="verde"
      data-saiu
      :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.SAIU')"
      :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.SAIU_APOIO')"
    />
    <AvisoDaJornada
      v-else-if="perguntas.length"
      tom="azul"
      icone="i-lucide-message-circle"
      data-ainda-la
      :titulo="
        $t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.TITULO', perguntas.length)
      "
      :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.TEXTO', perguntas.length)"
    >
      <template #acoes>
        <BotaoDaJornada
          secundario
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRAR')"
          :carregando="esperando === 'ver'"
          data-tirar
          @click="verAgora"
        />
      </template>
    </AvisoDaJornada>
    <ConfirmarTirar
      ref="janela"
      :perguntas="perguntas"
      :tirando="esperando === 'tirar'"
      @tirar="tirarAgora"
    />
  </div>
</template>
