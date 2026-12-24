<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import CanaisHeroi from 'dashboard/routes/dashboard/settings/inbox/canais/CanaisHeroi.vue';

// O topo escuro de Cuidar dos comentários (#4059): a foto e o começo do texto do post ou do anúncio, o que está acontecendo numa
// frase e, no destaque, a pessoa que espera ou o botão que resolve.
const props = defineProps({
  frase: { type: String, required: true },
  apoio: { type: String, default: '' },
  // { image_url, text, network } do post ou do anúncio; `nome`, quando ele não tem texto.
  post: { type: Object, default: null },
  nome: { type: String, default: '' },
});

const { t } = useI18n();
const ROTULO_LIMITE = 60;
const rotulo = computed(() => {
  const [linha] = (props.post?.text || '').trim().split('\n');
  if (!linha) return props.nome || t('META_ADS_COMMENTS_AI.SCREEN.TITLE');
  const letras = [...linha];
  return letras.length > ROTULO_LIMITE
    ? `${letras.slice(0, ROTULO_LIMITE).join('').trimEnd()}…`
    : linha;
});
const ICONE = {
  facebook: 'i-ri-facebook-circle-fill text-n-blue-9',
};
</script>

<template>
  <CanaisHeroi compacto :frase="frase" :rotulo="rotulo">
    <template #logo>
      <img
        v-if="post?.image_url"
        :src="post.image_url"
        alt=""
        class="size-9 shrink-0 rounded-lg object-cover"
      />
      <span
        v-else
        class="grid size-9 shrink-0 place-items-center rounded-lg bg-white/10"
        aria-hidden="true"
      >
        <span
          class="size-5"
          :class="ICONE[post?.network] || 'i-woot-instagram-color'"
        />
      </span>
    </template>
    <template v-if="apoio || $slots.apoio" #apoio>
      <slot name="apoio">
        <p>{{ apoio }}</p>
      </slot>
    </template>
    <template v-if="$slots.default" #destaque>
      <slot />
    </template>
  </CanaisHeroi>
</template>
