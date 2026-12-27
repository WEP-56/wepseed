import { createStore } from '@/lib/store';

/** 指着某条评论时，正文里对应的那一段会被轻轻托起 */
export const spotlight = createStore({ article: null as string | null, on: null as string | null });
